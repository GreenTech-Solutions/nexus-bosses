-- What every boss needs: a place 150-250 tiles from the beacon on the side the trial comes from, units that keep
-- living when their commands fail, orders against the player's base, and the precursor waves of the countdown.

local cfg = require("lib.nb_data")
local util = require("scripts.nb_util")

local M = {}

M.SPAWN_MIN = 150
M.SPAWN_MAX = 250
-- seconds between new orders for the units of a trial (M.redispatch)
M.REDISPATCH_SECONDS = 45
local PRECURSOR_MIN = 90
local PRECURSOR_MAX = 120
local ATTACK_RADIUS = 45
-- M.nearest_target looks near first: a boss above a large base has thousands of buildings in its full radius
local NEAR_RADII = { 8, 16, 32 }

---All player targets matching the requested filters.
---@param surface LuaSurface
---@param summon table
---@param position MapPosition
---@param radius number
---@param filter table|nil
---@return LuaEntity[]
function M.targets(surface, summon, position, radius, filter)
  filter = filter or {}
  local requires_claim = filter.claimed == true or (filter.claimed == nil and filter.military)
  local query = {
    position = position,
    radius = radius,
    force = summon.force,
    type = filter.types,
    is_military_target = filter.military or nil,
  }
  local candidates = {}
  for _, entity in ipairs(surface.find_entities_filtered(query)) do
    -- Fulgoran ruins belong to the player force, but only ones claimed by a player are valid targets.
    local is_fulgora_ruin = entity.name:find("^fulgoran%-ruin%-") ~= nil
    local excluded = filter.exclude and entity.unit_number and filter.exclude[entity.unit_number]
    if entity.valid and (not filter.building or entity.prototype.is_building)
      and entity.type ~= "lightning-attractor"
      and (not requires_claim or entity.last_user ~= nil)
      and (not is_fulgora_ruin or entity.last_user ~= nil)
      and not excluded then
      candidates[#candidates + 1] = entity
    end
  end
  return candidates
end

---The nearest player target matching the requested filters.
---@param surface LuaSurface
---@param summon table
---@param position MapPosition
---@param radius number
---@param filter table|nil
---@return LuaEntity|nil
function M.nearest_target(surface, summon, position, radius, filter)
  for _, near in ipairs(NEAR_RADII) do
    if near >= radius then break end
    local candidates = M.targets(surface, summon, position, near, filter)
    if #candidates > 0 then return surface.get_closest(position, candidates) end
  end
  local candidates = M.targets(surface, summon, position, radius, filter)
  return #candidates > 0 and surface.get_closest(position, candidates) or nil
end

---@param surface LuaSurface
---@param name string
---@param position MapPosition
---@return LuaEntity|nil
function M.create_unit(surface, name, position)
  local unit = surface.create_entity({ name = name, position = position, force = "enemy" })
  if unit then
    local ai = unit.ai_settings
    if ai then
      ai.allow_destroy_when_commands_fail = false
      ai.allow_try_return_to_spawner = false
    end
  end
  return unit
end

---The nearest building of the player around the beacon that enemies care about.
---@param surface LuaSurface
---@param position MapPosition where the attacker is
---@param summon table
---@return LuaEntity|nil
function M.nearest_building(surface, position, summon)
  -- The ruins of Fulgora on Nexus belong to the player force and can be military targets, but nobody built them:
  -- last_user tells them apart. Only military targets: a large base has tens of thousands of belts and poles.
  local targets = surface.find_entities_filtered({
    position = summon.position,
    radius = cfg.DEFENCE_RADIUS,
    force = summon.force,
    is_military_target = true,
  })
  local nearest, nearest_distance
  for _, target in ipairs(targets) do
    if target.last_user and target.type ~= "lightning-attractor" then
      local distance = util.distance(position, target.position)
      if not nearest_distance or distance < nearest_distance then
        nearest, nearest_distance = target, distance
      end
    end
  end
  return nearest
end

---@param target MapPosition
---@return Command
function M.attack_command(target)
  return {
    type = defines.command.compound,
    structure_type = defines.compound_command.return_last,
    commands = {
      {
        type = defines.command.attack_area,
        destination = target,
        radius = ATTACK_RADIUS,
        distraction = defines.distraction.by_anything,
      },
      { type = defines.command.wander, radius = ATTACK_RADIUS, distraction = defines.distraction.by_enemy },
    },
  }
end

---Sends units against the target: walkers as one group, flyers as another (a group keeps the pace of the slowest).
---@param surface LuaSurface
---@param units LuaEntity[]
---@param target MapPosition
function M.dispatch(surface, units, target)
  ---@type LuaEntity[], LuaEntity[]
  local walkers, flyers = {}, {}
  for _, unit in ipairs(units) do
    if unit.valid and unit.commandable then
      local batch = unit.name:find("^flying%-") and flyers or walkers
      batch[#batch + 1] = unit
    end
  end
  for _, members in ipairs({ walkers, flyers }) do
    if #members > 0 then
      local group = surface.create_unit_group({ position = members[1].position, force = members[1].force })
      for _, unit in ipairs(members) do
        group.add_member(unit)
      end
      group.set_command(M.attack_command(target))
      group.start_moving()
    end
  end
end

---The units a spawner has bred go for the building nearest to it, or for the beacon when there is none.
---@param summon table
---@param surface LuaSurface
---@param spawner LuaEntity
function M.send_spawner_units(summon, surface, spawner)
  local target = M.nearest_building(surface, spawner.position, summon)
  local destination = target and target.position or summon.position
  for _, unit in ipairs(spawner.units) do
    (unit.commandable --[[@as LuaCommandable]]).set_command(M.attack_command(destination))
  end
end

---New orders for the units of the trial: the nearest building, or the beacon when there is none.
---@param summon table
---@param surface LuaSurface
---@param units LuaEntity[]
function M.redispatch(summon, surface, units)
  if #units == 0 then
    return
  end
  local target = M.nearest_building(surface, units[1].position, summon)
  M.dispatch(surface, units, target and target.position or summon.position)
end

---A place for the boss on the side of the trial. What was not perfect about it is kept for the state of the remote
---interface and said in the chat.
---@param summon table
---@param surface LuaSurface
---@param name string entity prototype
---@return MapPosition|nil
function M.find_position(summon, surface, name)
  local position, note = util.find_spawn_position(surface, summon.position, summon.angle, name, M.SPAWN_MIN,
    M.SPAWN_MAX, summon.force)
  if position then
    summon.spawn_distance = util.distance(position, summon.position)
    summon.spawn_note = note
  end
  return position
end

---Asks the map generator for the ring where the boss will appear, while the countdown runs: by its end the chunks
---exist and the search does not generate them in one tick.
---@param surface LuaSurface
---@param position MapPosition
function M.request_land(surface, position)
  surface.request_to_generate_chunks(position, math.ceil(M.SPAWN_MAX / 32) + 1)
end

---A wave of the countdown: units of the boss's kind come from its side for the beacon.
---@param summon table
---@param surface LuaSurface
---@return MapPosition|nil where they come from
function M.precursor_wave(summon, surface)
  local boss = cfg.BOSSES[summon.boss]
  local count = cfg.CIRCLES[boss.circle].precursors
  local names = boss.precursors
  local origin = util.offset(summon.position, summon.angle + (math.random() - 0.5) * 0.4,
    PRECURSOR_MIN + math.random() * (PRECURSOR_MAX - PRECURSOR_MIN))
  util.ensure_generated(surface, origin)
  local units = {}
  for index = 1, count do
    local name = names[(index - 1) % #names + 1]
    local spot = surface.find_non_colliding_position(name, origin, 16, 1)
    local unit = spot and M.create_unit(surface, name, spot)
    if unit then
      units[#units + 1] = unit
    end
  end
  if #units == 0 then
    return nil
  end
  M.dispatch(surface, units, summon.position)
  return origin
end

return M
