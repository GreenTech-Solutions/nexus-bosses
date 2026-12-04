-- The Watcher keeps its distance, marks nearby player buildings and sends electric drones to the base.

local cfg = require("lib.nb_data")
local util = require("scripts.nb_util")
local records = require("scripts.nb_records")
local spawn = require("scripts.nb_spawn")
local strike = require("scripts.nb_strike")
local spider = require("scripts.nb_spider")

local M = {}

local DRONE = cfg.WATCHER_DRONE
local DRONES = 6
local WAVE_SECONDS = 60
local MARK_SECONDS = 12
local MARK_RADIUS = 60
local TELEGRAPH_TICKS = 4 * 60
local APPROACH_SECONDS = 18
local STAND_OFF = 30
local STAND_OFF_TOLERANCE = 2
local STAND_OFF_ADJUSTMENTS = 8
-- The saucer flies past its autopilot destination before it stops: 4.3 tiles in a test run, so a point exactly
-- STAND_OFF from a building ended 25.7 tiles from it. It aims this much farther out.
local OVERSHOOT = 6
local ROCKETS = 4
local AMMO = { { name = cfg.WATCHER_AMMO, count = 1 } }

---@param surface LuaSurface
---@param saucer LuaEntity
---@param target LuaEntity
---@return MapPosition.struct|nil
local function safe_approach_point(surface, saucer, target)
  local sx, sy = util.xy(saucer.position)
  local tx, ty = util.xy(target.position)
  local dx, dy = sx - tx, sy - ty
  local length = math.sqrt(dx * dx + dy * dy)
  if length == 0 then
    dx, dy, length = 1, 0, 1
  end
  local point = {
    x = tx + dx / length * (STAND_OFF + OVERSHOOT),
    y = ty + dy / length * (STAND_OFF + OVERSHOOT),
  }

  for _ = 1, STAND_OFF_ADJUSTMENTS do
    local building = surface.find_nearest_enemy({
      position = point,
      max_distance = STAND_OFF - STAND_OFF_TOLERANCE,
      force = "enemy",
    })
    if not building then
      return point
    end

    local bx, by = util.xy(building.position)
    dx, dy = point.x - bx, point.y - by
    length = math.sqrt(dx * dx + dy * dy)
    if length == 0 then
      return nil
    end
    point = {
      x = bx + dx / length * (STAND_OFF + OVERSHOOT),
      y = by + dy / length * (STAND_OFF + OVERSHOOT),
    }
  end

  -- Allow eight adjustments, then validate the last point without moving it again.
  if surface.find_nearest_enemy({
    position = point,
    max_distance = STAND_OFF - STAND_OFF_TOLERANCE,
    force = "enemy",
  }) then
    return nil
  end
  return point
end

---@param surface LuaSurface
---@param saucer LuaEntity
local function approach(surface, saucer)
  if not saucer.valid then
    return
  end
  local target = surface.find_nearest_enemy({
    position = saucer.position,
    max_distance = cfg.DEFENCE_RADIUS,
    force = "enemy",
  })
  if not target then
    return
  end

  local point = safe_approach_point(surface, saucer, target)
  if not point then
    saucer.autopilot_destination = nil
    return
  end
  saucer.autopilot_destination = nil
  saucer.add_autopilot_destination(point)
end

---@param summon NbSummon
---@param surface LuaSurface
---@return boolean ok
---@return string|nil message_key
function M.spawn(summon, surface)
  local position = spawn.find_position(summon, surface, cfg.WATCHER)
  local saucer = position and surface.create_entity({ name = cfg.WATCHER, position = position, force = "enemy" })
  if not saucer then
    return false, "msg-fail-position"
  end
  records.add(summon, saucer, true, "boss")
  local units = {}
  for _ = 1, DRONES do
    local drone_position = util.offset(saucer.position, math.random() * 2 * math.pi, math.random() * 8)
    local drone = spawn.create_unit(surface, DRONE, drone_position)
    if drone then
      records.add(summon, drone, false, "escort")
      units[#units + 1] = drone
    end
  end
  spider.supply(saucer, AMMO)
  summon.watcher = {
    last_wave = 0,
    last_approach = 0,
  }
  approach(surface, saucer)
  spawn.dispatch(surface, units, summon.position)
  return true, nil
end

---@param summon NbSummon
---@param surface LuaSurface
---@param _force LuaForce
function M.tick(summon, surface, _force)
  local boss = records.main(summon)
  if not boss then
    return
  end
  local saucer = boss.entity
  local state = assert(summon.watcher)
  local seconds = summon.active_seconds
  local drone_records = records.of_role(summon, "escort")
  local drone_count = #drone_records
  local drones = {}
  for _, record in ipairs(drone_records) do
    drones[#drones + 1] = record.entity
  end
  if seconds - state.last_wave >= WAVE_SECONDS then
    state.last_wave = seconds
    while drone_count < DRONES do
      local position = util.offset(saucer.position, math.random() * 2 * math.pi, math.random() * 8)
      local drone = spawn.create_unit(surface, DRONE, position)
      if not drone then
        break
      end
      records.add(summon, drone, false, "escort")
      drones[#drones + 1] = drone
      drone_count = drone_count + 1
    end
    spawn.dispatch(surface, drones, summon.position)
  end

  local mark_interval = util.interval(summon, MARK_SECONDS, true)
  if util.due(state, "next_mark", seconds, mark_interval) and drone_count > 0 then
    strike.mark(summon, surface, saucer, MARK_RADIUS, TELEGRAPH_TICKS)
  end

  if seconds - state.last_approach >= APPROACH_SECONDS then
    state.last_approach = seconds
    spider.supply(saucer, AMMO)
    approach(surface, saucer)
  end
end

---@param summon NbSummon
---@param surface LuaSurface
---@param _force LuaForce
---@param entry NbPending
function M.on_pending(summon, surface, _force, entry)
  if entry.kind ~= "strike" or #records.of_role(summon, "escort") == 0 then
    return
  end
  local target = entry.entities and entry.entities[1]
  if not (target and target.valid) then
    return
  end
  local source = records.main(summon)
  if not source then
    return
  end
  strike.fire(surface, source.entity, entry, ROCKETS)
end

---@param summon NbSummon
---@return LocalisedString
function M.status(summon)
  local interval = util.interval(summon, MARK_SECONDS, true)
  if not interval then
    return { "nexus-bosses.status-suppressed" }
  end
  local drones = #records.of_role(summon, "escort")
  local state = assert(summon.watcher)
  for _, entry in ipairs(summon.pending or {}) do
    if entry.kind == "strike" then
      return { "nexus-bosses.status-watcher-marking" }
    end
  end
  if drones == 0 then
    return { "nexus-bosses.status-watcher-no-drones" }
  end
  local next_mark = state.next_mark or (summon.active_seconds + (interval or 0))
  local remaining = math.max(0, math.ceil(next_mark - summon.active_seconds))
  return { "nexus-bosses.status-watcher-drones-next", drones, remaining }
end

return M
