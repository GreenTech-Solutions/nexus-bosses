-- Tests for keeping the monsters of Big Monsters off the planets: no worms from the map generator, the sweep and its
-- chat line.

local bm = require("scripts.nb_bm")

local NOTICE_TICKS = 5 * 60 * 60

---@return LuaEntity
local function spawner_on_nauvis()
  local surface = game.surfaces.nauvis
  surface.request_to_generate_chunks({ 300, 300 }, 2)
  surface.force_generate_chunk_requests()
  local position = surface.find_non_colliding_position("bm-spawner", { 300, 300 }, 60, 2)
  assert(position, "no place for a bm-spawner on Nauvis")
  local entity = surface.create_entity({ name = "bm-spawner", position = position, force = "enemy" })
  assert(entity, "could not create a bm-spawner on Nauvis")
  return entity
end

describe("Big Monsters off the planets", function()
  before_each(function()
    storage.bm_removed_pending = nil
    storage.bm_removed_notified = nil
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
end)
