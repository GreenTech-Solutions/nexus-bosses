-- Tests for keeping the monsters of Big Monsters off the planets: no worms from the map generator, the sweep and its
-- chat line.

local bm = require("scripts.nb_bm")
local helpers = require("tests.helpers")
local util = require("scripts.nb_util")

local NOTICE_TICKS = 5 * 60 * 60
local TEST_UNIT = "bm_fake_human_machine_gunner_5"
local FORBIDDEN_SURFACE = "nexus-bosses-test-forbidden"
local EVENTS_SETTING = "nexus-bosses-big-monsters-random-events"

---@type LuaEntity[]
local test_units = {}
---@type string
local original_events
---@type (fun(name: string): boolean)?
local original_allowed_surface
---@type (fun(names: string[]): integer)?
local original_sweep
---@type (fun(): LuaSurface?)?
local original_nexus
local sweep_calls = 0

---@param name string
---@param value any
local function set_setting(name, value)
  local setting = settings.global[name]
  if setting and setting.value ~= value then
    ---@diagnostic disable-next-line: assign-type-mismatch
    -- luacheck: ignore 122
    settings.global[name] = { value = value }
  end
end

---@param surface LuaSurface
local function prepare_surface(surface)
  surface.request_to_generate_chunks({ 300, 300 }, 2)
  surface.force_generate_chunk_requests()
end

---@param name string
---@return LuaSurface
local function existing_surface(name)
  local surface = game.get_surface(name)
  assert(surface, "the test surface is missing: " .. name)
  return surface
end

---@param surface LuaSurface
---@param force string
---@param name string|nil
---@return LuaEntity
local function unit_on(surface, force, name)
  name = name or TEST_UNIT
  prepare_surface(surface)
  local position = surface.find_non_colliding_position(name, { 300, 300 }, 60, 2)
  assert(position, "no place for " .. name .. " on " .. surface.name)
  local entity = surface.create_entity({ name = name, position = position, force = force })
  assert(entity, "could not create " .. name .. " on " .. surface.name)
  assert(entity.surface.name == surface.name, name .. " was created on the wrong surface")
  assert(entity.force.name == force, name .. " was created for the wrong force")
  test_units[#test_units + 1] = entity
  return entity
end

---@param entity LuaEntity
---@param surface LuaSurface
---@param message string
local function assert_on(entity, surface, message)
  assert(entity.valid, message .. ": unit was removed")
  assert(entity.surface.name == surface.name, message .. ": unit is on the wrong surface")
  assert(entity.force.name == "enemy", message .. ": unit has the wrong force")
end

---@param expected integer
local function assert_sweeps(expected)
  assert(sweep_calls == expected,
    "expected " .. expected .. " sweep calls, got " .. sweep_calls)
end

---@return nil
local function track_sweeps()
  local actual_sweep = bm.sweep
  original_sweep = actual_sweep
  sweep_calls = 0
  ---@param names string[]
  ---@return integer
  bm.sweep = function(names)
    sweep_calls = sweep_calls + 1
    return actual_sweep(names)
  end
end

---@return LuaEntity
local function spawner_on_nauvis()
  local surface = game.surfaces.nauvis
  surface.request_to_generate_chunks({ 300, 300 }, 2)
  surface.force_generate_chunk_requests()
  local position = surface.find_non_colliding_position("bm-spawner", { 300, 300 }, 60, 2)
  assert(position, "no place for a bm-spawner on Nauvis")
  local entity = surface.create_entity({ name = "bm-spawner", position = position, force = "enemy" })
  assert(entity, "could not create a bm-spawner on Nauvis")
  test_units[#test_units + 1] = entity
  return entity
end

describe("Big Monsters off the planets", function()
  before_each(function()
    original_events = settings.global[EVENTS_SETTING].value --[[@as string]]
    if original_events ~= "off" then
      set_setting(EVENTS_SETTING, "off")
    end

    test_units = {}
    original_sweep = nil
    original_nexus = nil
    original_allowed_surface = nil
    sweep_calls = 0
    local nexus = helpers.nexus()
    local nauvis = game.surfaces.nauvis
    local forbidden = game.get_surface(FORBIDDEN_SURFACE) or game.create_surface(FORBIDDEN_SURFACE)
    local fulgora = game.get_surface("fulgora") or game.planets["fulgora"].create_surface()
    prepare_surface(nexus)
    prepare_surface(nauvis)
    prepare_surface(forbidden)
    prepare_surface(fulgora)

    storage.bm_removed_pending = nil
    storage.bm_removed_notified = nil
    storage.bm_grown = nil
    storage.bm_next_check = nil
    local counts = {}
    storage.bm_counts = counts
    for _, name in ipairs(bm.sweep_names()) do
      counts[name] = game.forces.enemy.get_entity_count(name)
    end
  end)

  after_each(function()
    for _, entity in ipairs(test_units) do
      if entity.valid then
        entity.destroy()
      end
    end
    if original_sweep then
      bm.sweep = original_sweep
      original_sweep = nil
    end
    if original_nexus then
      util.nexus = original_nexus
      original_nexus = nil
    end
    if original_allowed_surface then
      bm.allowed_surface = original_allowed_surface
      original_allowed_surface = nil
    end
    set_setting(EVENTS_SETTING, original_events)
  end)

  test("the map generator places no worms of Big Monsters", function()
    for _, name in ipairs({ "maf-behemoth-worm-turret", "bm-worm-boss-acid-shooter" }) do
      local prototype = prototypes.entity[name] --[[@as LuaEntityPrototype?]]
      if not prototype then
        error(name .. " is missing")
      end
      assert(prototype.autoplace_specification == nil, name .. " still has an autoplace")
    end
  end)

  test("the sweep knows the pentapods of the Gleba invasion", function()
    local names = {}
    for _, name in ipairs(bm.sweep_names()) do
      names[name] = true
    end
    for _, name in ipairs({ "bm-small-wriggler-pentapod", "bm-big-stomper-pentapod", "bm-medium-strafer-pentapod" }) do
      if prototypes.entity[name] then
        assert(names[name], name .. " is not swept")
      end
    end
    assert(not names["bm-balack-ruin-vault"], "the sweep catches a monster of another mod")
  end)

  test("removals give one chat line per surface, the rest wait for the next window", function()
    assert(not bm.allowed_surface("nauvis"), "the test needs Big Monsters' events off on Nauvis")
    local first = spawner_on_nauvis()
    bm.on_second()
    assert(not first.valid, "the first spawner was not removed")
    local notified = storage.bm_removed_notified and storage.bm_removed_notified.nauvis
    assert(notified == game.tick, "the first removal printed no line")
    assert(storage.bm_removed_pending.nauvis == nil, "the printed count is still pending")

    local second = spawner_on_nauvis()
    bm.on_second()
    assert(not second.valid, "the second spawner was not removed")
    assert(storage.bm_removed_pending.nauvis == 1, "the second removal does not wait for the next window")
    assert(storage.bm_removed_notified.nauvis == notified, "a second line was printed inside the window")

    storage.bm_removed_notified.nauvis = game.tick - NOTICE_TICKS
    bm.on_second()
    assert(storage.bm_removed_pending.nauvis == nil, "the waiting count was not printed after the window")
  end)

  test("a count of a deleted surface is dropped", function()
    storage.bm_removed_pending = { ["nexus-bosses-gone"] = 3 }
    storage.bm_removed_notified = { ["nexus-bosses-gone"] = game.tick }
    bm.on_second()
    assert(storage.bm_removed_pending["nexus-bosses-gone"] == nil, "the count of a missing surface stays")
    assert(storage.bm_removed_notified["nexus-bosses-gone"] == nil, "the window of a missing surface stays")
  end)

  test("an enemy unit on Nexus does not trigger a sweep when events are off", function()
    local nexus = helpers.nexus()
    local entity = unit_on(nexus, "enemy")
    track_sweeps()
    bm.on_second()
    assert_on(entity, nexus, "the Nexus unit")
    assert_sweeps(0)
  end)

  test("consecutive increases on Nexus do not trigger a sweep", function()
    local nexus = helpers.nexus()
    local first = unit_on(nexus, "enemy")
    track_sweeps()
    bm.on_second()
    local second = unit_on(nexus, "enemy")
    bm.on_second()
    assert_on(first, nexus, "the first Nexus unit")
    assert_on(second, nexus, "the second Nexus unit")
    assert_sweeps(0)
  end)

  test("a forbidden unit is swept when the same prototype grows on Nexus", function()
    local nexus = helpers.nexus()
    local forbidden = existing_surface(FORBIDDEN_SURFACE)
    local own = unit_on(nexus, "enemy")
    local stray = unit_on(forbidden, "enemy")
    track_sweeps()
    bm.on_second()
    assert_on(own, nexus, "the Nexus unit")
    assert(not stray.valid, "the forbidden unit was not removed")
    assert_sweeps(1)
  end)

  test("a neutral unit on Nexus does not hide an enemy unit", function()
    local nexus = helpers.nexus()
    local forbidden = existing_surface(FORBIDDEN_SURFACE)
    local neutral = unit_on(nexus, "neutral")
    local stray = unit_on(forbidden, "enemy")
    track_sweeps()
    bm.on_second()
    assert(neutral.valid, "the neutral unit was removed")
    assert(neutral.surface.name == nexus.name, "the neutral unit is on the wrong surface")
    assert(neutral.force.name == "neutral", "the Nexus unit does not have the neutral force")
    assert(not stray.valid, "the forbidden enemy unit was not removed")
    assert_sweeps(1)
  end)

  test("an enemy unit on Nauvis stays when random events are on", function()
    set_setting(EVENTS_SETTING, "on")
    local nauvis = game.surfaces.nauvis
    local entity = unit_on(nauvis, "enemy")
    track_sweeps()
    bm.on_second()
    assert_on(entity, nauvis, "the Nauvis unit")
    assert_sweeps(0)
  end)

  test("a forbidden increase waits for the next random event check", function()
    set_setting(EVENTS_SETTING, "on")
    local nauvis = game.surfaces.nauvis
    local forbidden = existing_surface(FORBIDDEN_SURFACE)
    local allowed = unit_on(nauvis, "enemy")
    track_sweeps()
    bm.on_second()
    assert(storage.bm_next_check == game.tick + 600, "the next random event check is not 600 ticks away")

    local stray = unit_on(forbidden, "enemy")
    bm.on_second()
    assert_on(allowed, nauvis, "the Nauvis unit")
    assert_on(stray, forbidden, "the forbidden unit before the scheduled check")
    assert_sweeps(0)
    assert(storage.bm_grown and storage.bm_grown[TEST_UNIT], "the skipped increase was not retained")

    storage.bm_next_check = game.tick
    bm.on_second()
    assert_on(allowed, nauvis, "the Nauvis unit after the scheduled check")
    assert(not stray.valid, "the forbidden unit was not removed at the scheduled check")
    assert_sweeps(1)
    assert(storage.bm_grown == nil, "the accumulated increase was not cleared")
    assert(storage.bm_next_check == game.tick + 600, "the next check was not rescheduled")
  end)

  test("different forbidden prototypes accumulate until the scheduled check", function()
    set_setting(EVENTS_SETTING, "on")
    local forbidden = existing_surface(FORBIDDEN_SURFACE)
    storage.bm_next_check = game.tick + 600
    track_sweeps()
    local first = unit_on(forbidden, "enemy")
    bm.on_second()
    local second = unit_on(forbidden, "enemy", "bm_fake_human_machine_gunner_4")
    bm.on_second()
    assert_on(first, forbidden, "the first forbidden unit before the check")
    assert_on(second, forbidden, "the second forbidden unit before the check")
    assert_sweeps(0)
    assert(storage.bm_grown and storage.bm_grown[TEST_UNIT], "the first prototype was not retained")
    assert(storage.bm_grown["bm_fake_human_machine_gunner_4"], "the second prototype was not retained")

    storage.bm_next_check = game.tick
    bm.on_second()
    assert(not first.valid, "the first forbidden unit was not removed")
    assert(not second.valid, "the second forbidden unit was not removed")
    assert_sweeps(1)
  end)

  test("a Nexus increase avoids checking allowed surfaces", function()
    set_setting(EVENTS_SETTING, "on")
    assert(game.forces.enemy.get_entity_count(TEST_UNIT) == 0, "the test prototype already exists")
    local nexus = helpers.nexus()
    local entity = unit_on(nexus, "enemy")
    local allowed_calls = 0
    local actual_allowed_surface = bm.allowed_surface
    original_allowed_surface = actual_allowed_surface
    ---@param name string
    ---@return boolean
    bm.allowed_surface = function(name)
      allowed_calls = allowed_calls + 1
      return actual_allowed_surface(name)
    end
    track_sweeps()
    allowed_calls = 0
    bm.on_second()
    assert_on(entity, nexus, "the Nexus unit")
    assert_sweeps(0)
    assert(allowed_calls == 0, "allowed surfaces were checked despite the Nexus count explaining the increase")
  end)

  test("an obsolete grown prototype is discarded without a sweep", function()
    storage.bm_grown = { ["nexus-bosses-gone-prototype"] = true }
    track_sweeps()
    bm.on_second()
    assert(storage.bm_grown == nil, "the obsolete grown prototype was not cleared")
    assert_sweeps(0)
  end)

  test("a failed sweep does not repeat without a new increase", function()
    local forbidden = existing_surface(FORBIDDEN_SURFACE)
    local stray = unit_on(forbidden, "enemy")
    local actual_sweep = bm.sweep
    original_sweep = actual_sweep
    sweep_calls = 0
    ---@param _names string[]
    ---@return integer
    bm.sweep = function(_names)
      sweep_calls = sweep_calls + 1
      return 0
    end
    bm.on_second()
    assert_on(stray, forbidden, "the unremoved forbidden unit")
    assert(storage.bm_grown == nil, "the increase was not cleared after a failed sweep")
    bm.on_second()
    assert_sweeps(1)
    bm.sweep = actual_sweep
  end)

  test("events off ignore a future random event check", function()
    local forbidden = existing_surface(FORBIDDEN_SURFACE)
    local stray = unit_on(forbidden, "enemy")
    storage.bm_next_check = game.tick + 600
    track_sweeps()
    bm.on_second()
    assert(not stray.valid, "the forbidden unit was not removed immediately")
    assert_sweeps(1)
    assert(storage.bm_next_check == nil, "the random event check timer was not cleared")
  end)

  test("Fulgora can be allowed without changing Big Monsters settings", function()
    set_setting(EVENTS_SETTING, "on")
    original_allowed_surface = bm.allowed_surface
    local actual_allowed_surface = original_allowed_surface
    ---@param name string
    ---@return boolean
    bm.allowed_surface = function(name)
      return name == "fulgora" or actual_allowed_surface(name)
    end
    local fulgora = existing_surface("fulgora")
    local entity = unit_on(fulgora, "enemy")
    track_sweeps()
    bm.on_second()
    assert_on(entity, fulgora, "the Fulgora unit")
    assert_sweeps(0)
  end)

  test("Fulgora remains forbidden when Big Monsters events are on", function()
    set_setting(EVENTS_SETTING, "on")
    assert(not bm.allowed_surface("fulgora"), "Fulgora should be forbidden by the default planet setting")
    local fulgora = existing_surface("fulgora")
    local entity = unit_on(fulgora, "enemy")
    track_sweeps()
    bm.on_second()
    assert(not entity.valid, "the forbidden Fulgora unit was not removed")
    assert_sweeps(1)
  end)

  test("a missing Nexus does not prevent forbidden units from being swept", function()
    local forbidden = existing_surface(FORBIDDEN_SURFACE)
    local stray = unit_on(forbidden, "enemy")
    original_nexus = util.nexus
    ---@return LuaSurface?
    util.nexus = function()
      return nil
    end
    track_sweeps()
    bm.on_second()
    assert(not stray.valid, "the forbidden unit was not removed without a Nexus")
    assert_sweeps(1)
  end)
end)
