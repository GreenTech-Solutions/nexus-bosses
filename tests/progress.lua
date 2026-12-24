-- Tests for first-victory events and the order of victory settlement.

local cfg = require("lib.nb_data")
local progress = require("scripts.nb_progress")

local FORCE_PREFIX = "nexus-bosses-progress-test-"
local test_force_names = {}

---@param suffix string
---@return LuaForce
local function test_force(suffix)
  local name = FORCE_PREFIX .. suffix
  local force = game.forces[name] or game.create_force(name)
  storage.progress[name] = { defeated = {} }
  test_force_names[#test_force_names + 1] = name
  return force
end

describe("first-victory event", function()
  after_each(function()
    script.on_event(cfg.BOSS_DEFEATED_EVENT, nil)
    for _, force_name in ipairs(test_force_names) do
      storage.progress[force_name] = nil
    end
    test_force_names = {}
  end)

  test("the first victory raises one event after settlement and records its fields", function()
    local force = test_force("first")
    local settled = false
    local settled_when_raised = false
    local event_count = 0
    local event_force_index
    local event_force_name
    local event_boss_id
    ---@type {ok: boolean, state: {defeated: table<string, table<string, boolean>>}|nil}
    local event_snapshot = { ok = false, state = nil }
    ---@param event NbBossDefeatedEvent
    local function on_boss_defeated(event)
      event_count = event_count + 1
      event_force_index = event.force_index
      event_force_name = event.force_name
      event_boss_id = event.boss_id
      settled_when_raised = settled
      local ok, state = pcall(function()
        return remote.call("nexus-bosses", "get_state")
      end)
      event_snapshot.ok = ok
      event_snapshot.state = state
    end
    script.on_event(cfg.BOSS_DEFEATED_EVENT, on_boss_defeated)

    progress.record_victory(force, "arachnid-queen", function(first)
      assert(first, "the first victory was marked as a repeat")
      settled = true
    end)

    assert(event_count == 1, "the first victory did not raise exactly one event")
    assert(event_force_index == force.index, "the event has the wrong force index")
    assert(event_force_name == force.name, "the event has the wrong force name")
    assert(event_boss_id == "arachnid-queen", "the event has the wrong boss id")
    assert(settled_when_raised, "the event was raised before victory settlement")
    assert(event_snapshot.ok, "get_state failed in the event handler")
    assert(event_snapshot.state and event_snapshot.state.defeated[force.name]
      and event_snapshot.state.defeated[force.name]["arachnid-queen"],
      "the event handler could not see the recorded victory")
  end)

  test("a repeated victory does not raise an event and settles as a repeat", function()
    local force = test_force("repeat")
    local event_count = 0
    local first_values = {}
    script.on_event(cfg.BOSS_DEFEATED_EVENT, function()
      event_count = event_count + 1
    end)

    progress.record_victory(force, "watcher", function(first)
      first_values[#first_values + 1] = first
    end)
    progress.record_victory(force, "watcher", function(first)
      first_values[#first_values + 1] = first
    end)

    assert(event_count == 1, "the repeated victory raised an event")
    assert(first_values[1] == true and first_values[2] == false, "settle did not distinguish the repeated victory")
  end)

  test("another force can raise its own event for the same boss", function()
    local first_force = test_force("same-boss-first")
    local other_force = test_force("same-boss-other")
    progress.record_victory(first_force, "rogue-spidertron", function() end)

    local event_count = 0
    local event_force_index
    local event_force_name
    local event_boss_id
    ---@param event NbBossDefeatedEvent
    local function on_boss_defeated(event)
      event_count = event_count + 1
      event_force_index = event.force_index
      event_force_name = event.force_name
      event_boss_id = event.boss_id
    end
    script.on_event(cfg.BOSS_DEFEATED_EVENT, on_boss_defeated)
    progress.record_victory(other_force, "rogue-spidertron", function() end)

    assert(event_count == 1, "the other force did not raise its own event")
    assert(event_force_index == other_force.index, "the other force's event has the wrong force index")
    assert(event_force_name == other_force.name, "the other force's event has the wrong force name")
    assert(event_boss_id == "rogue-spidertron", "the other force's event has the wrong boss id")
  end)

  test("the remote defeat call raises one event", function()
    local force = test_force("remote")
    local event_count = 0
    local event_force_index
    local event_force_name
    local event_boss_id
    ---@param event NbBossDefeatedEvent
    local function on_boss_defeated(event)
      event_count = event_count + 1
      event_force_index = event.force_index
      event_force_name = event.force_name
      event_boss_id = event.boss_id
    end
    script.on_event(cfg.BOSS_DEFEATED_EVENT, on_boss_defeated)

    remote.call("nexus-bosses", "defeat", force.name, "colossus")

    assert(event_count == 1, "the remote defeat call did not raise exactly one event")
    assert(event_force_index == force.index and event_force_name == force.name,
      "the remote defeat event has the wrong force")
    assert(event_boss_id == "colossus", "the remote defeat event has the wrong boss id")
  end)

  test("the third first-circle defeat raises its event after researching the reward", function()
    local force = test_force("first-circle")
    local circle = cfg.CIRCLES[1]
    local reward_name = assert(circle.reward, "the first circle has no reward technology")
    local reward = force.technologies[reward_name]
    reward.researched = false
    local third_boss = circle.bosses[3]
    local event_count = 0
    local reward_researched_when_raised = false
    ---@param event NbBossDefeatedEvent
    local function on_boss_defeated(event)
      event_count = event_count + 1
      if event.boss_id == third_boss then
        reward_researched_when_raised = reward.researched
      end
    end
    script.on_event(cfg.BOSS_DEFEATED_EVENT, on_boss_defeated)

    for _, boss_id in ipairs(circle.bosses) do
      remote.call("nexus-bosses", "defeat", force.name, boss_id)
    end

    assert(event_count == #circle.bosses, "the first-circle defeats did not each raise one event")
    -- This ordering is what razi relies on; it is not a public API guarantee.
    assert(reward_researched_when_raised, "the reward technology was not researched before the third defeat event")
  end)

  test("merging forces carries a victory without raising an event", function()
    local source = test_force("merge-source")
    local destination = test_force("merge-destination")
    local source_name = source.name
    local destination_name = destination.name
    progress.record_victory(source, "devourer", function() end)

    local event_count = 0
    script.on_event(cfg.BOSS_DEFEATED_EVENT, function()
      event_count = event_count + 1
    end)
    game.merge_forces(source_name, destination_name)

    local elapsed = 0
    async(2)
    on_tick(function()
      elapsed = elapsed + 1
      if elapsed >= 2 then
        assert(event_count == 0, "merging forces raised a boss-defeated event")
        assert(storage.progress[source_name] == nil, "the source force progress was not removed after the merge")
        local state = remote.call("nexus-bosses", "get_state") --[[@as {defeated: table<string, table<string, boolean>>}|nil]]
        assert(state and state.defeated[destination_name] and state.defeated[destination_name].devourer,
          "the destination force did not inherit the source victory")
        done()
        return false
      end
    end)
  end)
end)
