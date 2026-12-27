-- Tests for pylon weakening and the harder lair fights.

local cfg = require("lib.nb_data")
local helpers = require("tests.helpers")
local util = require("scripts.nb_util")
local bearing = require("scripts.nb_bearing")

---@param surface LuaSurface
---@param position MapPosition
---@param name string
---@param quality string|nil
---@return integer
local function item_count(surface, position, name, quality)
  local count = 0
  for _, entity in ipairs(surface.find_entities_filtered({
    position = position,
    radius = 8,
    name = "item-on-ground",
  })) do
    local stack = entity.stack
    if entity.valid and stack.valid_for_read and stack.name == name and (not quality or stack.quality.name == quality) then
      count = count + stack.count
    end
  end
  return count
end

---@param recipe LuaRecipePrototype
---@param name string
---@return number|nil
local function ingredient_amount(recipe, name)
  for _, ingredient in ipairs(recipe.ingredients) do
    if ingredient.name == name then
      return ingredient.amount
    end
  end
  return nil
end

---@param recipe_name string
---@param circle NbCircle
---@param circle_index integer
---@param cost number
local function check_beacon_recipe(recipe_name, circle, circle_index, cost)
  local recipe = prototypes.recipe[recipe_name]
  local alloy = math.max(1, math.floor(circle.alloy * cost + 0.5))
  local parts = math.max(1, math.floor(circle.parts * cost + 0.5))
  assert(ingredient_amount(recipe, cfg.ALLOY_ITEM) == alloy,
    recipe_name .. " does not take the expected amount of omega alloy")
  assert(ingredient_amount(recipe, circle.part) == parts,
    recipe_name .. " does not take the expected amount of its stage part")
  if circle_index < 3 then
    assert(ingredient_amount(recipe, "advanced-photon-processor") == nil,
      recipe_name .. " still takes advanced photon processors")
  end
end

describe("pylon and lair mechanics", function()
  before_each(function()
    helpers.reset()
    helpers.nexus()
  end)

  test("mechanic intervals account for pylon weakening and lair frequency", function()
    local base = { weaken = 0, frequency = 1 }
    assert(util.interval(base, 12) == 12, "an unmodified interval should stay unchanged")
    assert(util.interval({ weaken = 0.5, frequency = 1 }, 12, true) == 24,
      "a half-strength pylon should double a weakened mechanic's interval")
    assert(util.interval({ weaken = 0.5, frequency = 1 }, 12) == 12,
      "a pylon should not change a mechanic that is weakened by frequency")
    assert(util.interval({ weaken = 1, frequency = 1 }, 12, true) == nil,
      "a legendary pylon should disable a weakened mechanic")
    assert(util.interval({ weaken = 1, frequency = 1 }, 12) == 12,
      "a legendary pylon should not disable an unaffected interval")
    local lair_interval = util.interval({ weaken = 0, frequency = 4 / 3 }, 12)
    assert(lair_interval and math.abs(lair_interval - 9) < 0.0001,
      "a lair should make the mechanic more frequent")
    assert(util.frequency({ frequency = 1.6, phase_index = 2 }) == 2,
      "lair and health escalation should stop at the shared frequency cap")
    assert(util.frequency({ frequency = 1, phase_index = 1 }) == 1.25,
      "the first health phase should increase mechanic frequency by 25 %")
    assert(util.interval({ frequency = 1, phase_index = 2 }, 12) == 8,
      "the second health phase should shorten a 12-second interval to eight seconds")
  end)

  test("mechanic due timers start once, repeat, and clear on a nil interval", function()
    local state = {}
    assert(not util.due(state, "mark", 0, 12), "the first timer call should only set its next use")
    assert(state.mark == 12, "the timer did not store its next use")
    assert(not util.due(state, "mark", 11, 12), "the timer fired before its interval")
    assert(util.due(state, "mark", 12, 12), "the timer did not fire at its next use")
    assert(state.mark == 24, "the repeating timer did not move to its next use")
    assert(not util.due(state, "mark", 13, nil), "a nil interval should never fire")
    assert(state.mark == nil, "a nil interval should clear its stored use")
    assert(not util.due(state, "mark", 24, nil), "a nil interval should remain disabled")
  end)

  test("a pylon trades half the lair loot for a trophy of its quality", function()
    local surface = helpers.nexus()
    local force = game.forces.player
    local boss_id = "arachnid-queen"
    local position = { x = 80, y = 80 }
    bearing.repair_pylon(force, boss_id, "rare")

    local circle = cfg.CIRCLES[cfg.BOSSES[boss_id].circle]
    local cost = settings.startup["nexus-bosses-beacon-cost"].value --[[@as number]]
    local trophy = cfg.trophy_name(boss_id)
    local alloy_before = item_count(surface, position, cfg.ALLOY_ITEM)
    local parts_before = item_count(surface, position, circle.part)
    local trophy_before = item_count(surface, position, trophy, "rare")
    local wins_before = bearing.wins_of(force.name, boss_id)

    bearing.lair_victory(force, surface, boss_id, position, 0.5)

    assert(item_count(surface, position, trophy, "rare") == trophy_before + 1,
      "the pylon lair victory did not drop a rare second trophy")
    assert(item_count(surface, position, cfg.ALLOY_ITEM) - alloy_before
      == math.max(1, math.floor(circle.alloy * cost * cfg.LAIR_LOOT_SHARE_PYLON + 0.5)),
      "the pylon lair victory did not drop half the beacon recipe's alloy")
    assert(item_count(surface, position, circle.part) - parts_before
      == math.max(1, math.floor(circle.parts * cost * cfg.LAIR_LOOT_SHARE_PYLON + 0.5)),
      "the pylon lair victory did not drop half the beacon recipe's parts")
    assert(bearing.wins_of(force.name, boss_id) == wins_before + 1,
      "the pylon lair victory did not increase the win count")
  end)

  test("the pylon gives back an armor with its equipment", function()
    local player = assert(game.get_player(1), "the first test player is missing")
    remote.call("nexus-bosses", "find_lair", "player", "watcher")
    local pylon = storage.bearing.pylons["watcher"] --[[@as LuaEntity]]
    local slot = assert(pylon.get_inventory(defines.inventory.chest), "the pylon has no slot")[1]
    slot.set_stack({ name = "power-armor", count = 1 })
    assert(slot.grid, "the armor has no grid").put({ name = "battery-equipment" })
    bearing.on_pylon_closed(player, pylon)
    assert(not slot.valid_for_read, "the pylon kept the armor")

    local returned = {}
    for _, inventory in pairs({ player.get_main_inventory(), player.get_inventory(defines.inventory.character_armor) }) do
      for index = 1, #inventory do
        returned[#returned + 1] = inventory[index]
      end
    end
    for _, entity in ipairs(pylon.surface.find_entities_filtered({ position = pylon.position, radius = 16, type = "item-entity" })) do
      returned[#returned + 1] = entity.stack
    end
    local equipment
    for _, stack in ipairs(returned) do
      if stack.valid_for_read and stack.name == "power-armor" then
        equipment = stack.grid and stack.grid.count("battery-equipment")
        stack.clear()
      end
    end
    assert(equipment == 1, "the armor came back without its equipment")
  end)

  test("a merged force hands over its lairs, wins and pylons", function()
    local force = game.forces.player
    local source = game.create_force("lair-merge-source")
    local better, worse = "devourer", "twin-maws"
    remote.call("nexus-bosses", "find_lair", source.name, better)
    bearing.repair_pylon(force, better, "uncommon")
    bearing.repair_pylon(source, better, "rare")
    bearing.repair_pylon(force, worse, "epic")
    bearing.repair_pylon(source, worse, "rare")
    local wins_before = bearing.wins_of(force.name, better)
    bearing.lair_victory(source, helpers.nexus(), better, { x = 80, y = -80 }, 0)

    bearing.on_forces_merged(source.name, force)
    assert(bearing.is_found(force.name, better), "the found lair was lost")
    assert(bearing.wins_of(force.name, better) == wins_before + 1, "the lair win was lost")
    assert(bearing.pylon_quality(force.name, better) == "rare", "the better pylon was lost")
    assert(bearing.pylon_quality(force.name, worse) == "epic", "a worse pylon replaced a better one")
    assert(not bearing.is_found(source.name, better) and not bearing.pylon_quality(source.name, better),
      "the merged force kept its records")
    game.merge_forces(source, force)
  end)

  test("a lair victory without a pylon upgrades the trophy and drops a full recipe", function()
    local surface = helpers.nexus()
    local force = game.forces.player
    local boss_id = "watcher"
    local position = { x = -80, y = 80 }
    local quality = bearing.next_quality(force.name, boss_id)
    local circle = cfg.CIRCLES[cfg.BOSSES[boss_id].circle]
    local cost = settings.startup["nexus-bosses-beacon-cost"].value --[[@as number]]
    local trophy = cfg.trophy_name(boss_id)
    local alloy_before = item_count(surface, position, cfg.ALLOY_ITEM)
    local parts_before = item_count(surface, position, circle.part)
    local trophy_before = item_count(surface, position, trophy, quality)
    local wins_before = bearing.wins_of(force.name, boss_id)

    bearing.lair_victory(force, surface, boss_id, position, 0)

    assert(item_count(surface, position, trophy, quality) == trophy_before + 1,
      "the lair victory without a pylon did not upgrade its second trophy")
    assert(item_count(surface, position, cfg.ALLOY_ITEM) - alloy_before
      == math.max(1, math.floor(circle.alloy * cost * cfg.LAIR_LOOT_SHARE + 0.5)),
      "the lair victory without a pylon did not drop the full recipe's alloy")
    assert(item_count(surface, position, circle.part) - parts_before
      == math.max(1, math.floor(circle.parts * cost * cfg.LAIR_LOOT_SHARE + 0.5)),
      "the lair victory without a pylon did not drop the full recipe's parts")
    assert(bearing.wins_of(force.name, boss_id) == wins_before + 1,
      "the lair victory without a pylon did not increase the win count")
  end)

  test("each beacon and the direction finder take the omega alloy and the part of their stage", function()
    local cost = settings.startup["nexus-bosses-beacon-cost"].value --[[@as number]]
    for circle_index, circle in ipairs(cfg.CIRCLES) do
      for _, id in ipairs(circle.bosses) do
        check_beacon_recipe(cfg.beacon_name(id), circle, circle_index, cost)
        if id == cfg.CHARGED_BOSS then
          for charge = 1, cfg.CHARGES do
            check_beacon_recipe(cfg.charged_beacon_name(charge), circle, circle_index, cost)
          end
        end
      end
    end

    local finder = prototypes.recipe[cfg.FINDER]
    assert(ingredient_amount(finder, cfg.ALLOY_ITEM) == 20,
      "the direction finder does not take 20 omega alloy")
    assert(ingredient_amount(finder, cfg.CIRCLES[1].part) == 2,
      "the direction finder does not take two parts of the Whisper")
  end)

  test("a legendary pylon leaves the Queen at full health and prevents her nests", function()
    helpers.nexus()
    local lair = remote.call("nexus-bosses", "find_lair", "player", "arachnid-queen") --[[@as MapPosition.struct|nil]]
    assert(lair, "the Queen lair was not found")
    remote.call("nexus-bosses", "repair_pylon", "player", "arachnid-queen", "legendary")
    helpers.light("arachnid-queen", lair)

    local damaged_at
    helpers.on_active(1200, function(summon, ticks_since_active)
      if not damaged_at then
        assert(summon.lair and summon.weaken == 1, "the Queen summon did not receive its legendary pylon")
        local queen = helpers.tracked(summon, "boss", cfg.QUEEN)
        assert(queen and queen.health and queen.initial, "the Queen is missing from the summon snapshot")
        assert(math.abs(queen.health - queen.initial) <= 1, "the Queen's health changed when she appeared")
        assert(remote.call("nexus-bosses", "set_tracked_health", queen.unit_number, queen.initial * 0.6),
          "the Queen health could not be lowered below two thirds")
        damaged_at = game.tick
      elseif damaged_at and game.tick >= damaged_at + 5 * 60 then
        assert(helpers.role_count(summon, "nest") == 0 and not helpers.pending(summon, "nests"),
          "the legendary pylon did not disable the Queen's nests")
        helpers.reset()
        return true
      end
      if ticks_since_active >= 1200 then
        error("the Queen lair test timed out: " .. helpers.describe_summon(summon))
      end
    end)
  end)

  test("a rare pylon sets the Storm Guardian weakening in the summon snapshot", function()
    local lair = remote.call("nexus-bosses", "find_lair", "player", "storm-guardian") --[[@as MapPosition.struct|nil]]
    assert(lair, "the Storm Guardian lair was not found")
    remote.call("nexus-bosses", "repair_pylon", "player", "storm-guardian", "rare")
    helpers.light("storm-guardian", lair)

    helpers.on_active(1200, function(summon)
      assert(summon.lair and math.abs(summon.weaken - 0.5) < 0.0001,
        "the rare pylon did not weaken the Storm Guardian by 50 %")
      helpers.reset()
      return true
    end)
  end)

  test("a rare pylon leaves three soldiers in the Commander's lair drop", function()
    local lair = remote.call("nexus-bosses", "find_lair", "player", "last-commander") --[[@as MapPosition.struct|nil]]
    assert(lair, "the Last Commander lair was not found")
    remote.call("nexus-bosses", "repair_pylon", "player", "last-commander", "rare")
    helpers.light("last-commander", lair)

    helpers.on_active(6000, function(summon, ticks_since_active)
      assert(summon.lair and math.abs(summon.weaken - 0.5) < 0.0001,
        "the rare pylon did not weaken the Commander by 50 %")
      if helpers.pending(summon, "drop") then
        local pending_data = remote.call("nexus-bosses", "get_pending_data")
        ---@cast pending_data {kind: string, at: integer, data: table}[]
        for _, entry in ipairs(pending_data) do
          if entry.kind == "drop" then
            assert(entry.data.count == 3, "the rare pylon did not reduce the Commander drop to three soldiers")
            return true
          end
        end
        error("the Commander drop has no debug data")
      end
      if ticks_since_active >= 6000 then
        error("the Commander did not queue its lair drop in time: " .. helpers.describe_summon(summon))
      end
    end)
  end)
end)
