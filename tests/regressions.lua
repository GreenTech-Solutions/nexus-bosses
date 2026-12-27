-- Regression tests for bugs found after a release.

local helpers = require("tests.helpers")
local storms = require("scripts.nb_storms")
local util = require("scripts.nb_util")

describe("regressions", function()
  before_each(function()
    helpers.reset()
    helpers.nexus()
  end)

  test("an active storm with no eligible ruins does not crash", function()
    local saved_storm_active = util.storm_active
    local saved_ruins = storage.storms.ruins
    local saved_awake = storage.storms.awake
    local saved_woken = storage.storms.woken
    local saved_raging = storage.storms.raging
    local saved_next_wake = storage.storms.next_wake
    local player = assert(game.get_player(1), "the first test player is missing")
    local old_character = player.character
    local old_position = old_character and util.copy_position(old_character.position)
    local old_surface = old_character and old_character.surface
    local temporary_character
    local surface = helpers.nexus()
    local position = surface.find_non_colliding_position("character", { x = 0, y = 0 }, 20, 0.5)
      or { x = 0, y = 0 }
    after_test(function()
      util.storm_active = saved_storm_active
      storage.storms.ruins = saved_ruins
      storage.storms.awake = saved_awake
      storage.storms.woken = saved_woken
      storage.storms.raging = saved_raging
      storage.storms.next_wake = saved_next_wake
      if old_character and old_character.valid then
        player.teleport(old_position --[[@as MapPosition]], old_surface)
      else
        player.set_controller({ type = defines.controllers.god })
        if temporary_character and temporary_character.valid then
          temporary_character.destroy()
        end
      end
    end)

    if old_character then
      player.teleport(position, surface)
    else
      temporary_character = surface.create_entity({ name = "character", position = position, force = player.force })
      assert(temporary_character, "could not create a character on Nexus")
      player.set_controller({ type = defines.controllers.character, character = temporary_character })
    end

    util.storm_active = function()
      return true
    end
    storage.storms.ruins = {}
    storage.storms.awake = {}
    storage.storms.woken = {}
    storage.storms.raging = true
    storage.storms.next_wake = game.tick - 1

    local ok, failure = pcall(function()
      storms.on_second(game.tick)
    end)

    assert(ok, "an active storm with no eligible ruins crashed: " .. tostring(failure))
  end)

  test("a pending guard attack follows its force through a merge", function()
    local source_name = "nexus-bosses-merge-source-" .. game.tick
    local destination_name = "nexus-bosses-merge-destination-" .. game.tick
    local source = game.forces[source_name] or game.create_force(source_name)
    local destination = game.forces[destination_name] or game.create_force(destination_name)
    local previous_pending = storage.guards.pending
    storage.guards.pending = {
      {
        at = game.tick + 10,
        boss_id = "arachnid-queen",
        position = { x = 0, y = 0 },
        force_name = source.name,
      },
    }
    after_test(function()
      storage.guards.pending = previous_pending
    end)

    game.merge_forces(source.name, destination.name)

    local elapsed = 0
    async(2)
    on_tick(function()
      elapsed = elapsed + 1
      if elapsed < 2 then
        return
      end
      local pending = storage.guards.pending[1]
      assert(pending and pending.force_name == destination.name,
        "the pending guard attack still targets the removed source force")
      done()
      return false
    end)
  end)
end)
