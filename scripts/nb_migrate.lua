-- Migrations for saves from earlier versions of Nexus Bosses. Each one runs once: storage.migrated[name] marks it done.
-- A new game has nothing to migrate, so on_init marks every migration done (M.mark_done).

local cfg = require("lib.nb_data")
local summon = require("scripts.nb_summon")
local expedition = require("scripts.nb_expedition")
local bearing = require("scripts.nb_bearing")
local story = require("scripts.nb_story")
local vault = require("scripts.nb_vault")

local M = {}

-- The camp used to put this item in its ship.
local OLD_CAMP_ITEM = "advanced-photon-processor"
-- Any additional processors in an old camp were put there by the player.
local OLD_CAMP_COUNT = 3

-- Every migration of M.run, in order; a new migration is added here too.
M.NAMES = { "bm-summon", "vault-relic", "lair-guards", "glyphs", "whisper-timers", "camp-parts" }

---Marks every migration as done for a new game.
---@return nil
function M.mark_done()
  storage.migrated = storage.migrated or {}
  for _, name in ipairs(M.NAMES) do
    storage.migrated[name] = true
  end
end

---Runs each migration once when the mod configuration changes.
function M.run()
  storage.migrated = storage.migrated or {}
  local migrated = storage.migrated

  if not migrated["bm-summon"] then
    local active = storage.summon
    if active and active.bm then
      summon.cancel_refund("msg-summon-cancelled-update")
    end
    migrated["bm-summon"] = true
  end

  if not migrated["vault-relic"] then
    vault.init()
    migrated["vault-relic"] = true
  end

  if not migrated["lair-guards"] then
    storage.guards = storage.guards or {}
    storage.guards.done = storage.guards.done or {}
    for _, force in pairs(game.forces) do
      if force.name ~= "enemy" and force.name ~= "neutral" then
        for _, boss_id in ipairs(cfg.ORDER) do
          local pylon = storage.bearing.pylons[boss_id]
          if bearing.is_found(force.name, boss_id)
            and (bearing.wins_of(force.name, boss_id) > 0 or (pylon and pylon.valid)) then
            storage.guards.done["lair:" .. boss_id] = true
          end
        end
      end
    end
    migrated["lair-guards"] = true
  end

  if not migrated.glyphs then
    for _, force in pairs(game.forces) do
      if force.name ~= "enemy" and force.name ~= "neutral" then
        if story.is_found(force.name, "camp") then
          vault.earn(force, "camp")
        end

        local all_logs = true
        local has_lair_win = false
        for _, boss_id in ipairs(cfg.ORDER) do
          if not expedition.has_log(force.name, boss_id) then
            all_logs = false
          end
          if bearing.wins_of(force.name, boss_id) > 0 then
            has_lair_win = true
          end
        end
        if all_logs then
          vault.earn(force, "logs")
        end
        if has_lair_win then
          vault.earn(force, "lair")
        end
      end
    end
    migrated.glyphs = true
  end

  if not migrated["whisper-timers"] then
    storage.whisper.next = {}
    migrated["whisper-timers"] = true
  end

  if not migrated["camp-parts"] then
    -- Before this version, the camp put advanced photon processors in the ship. The Whisper beacon now takes its
    -- stage part, so an existing camp receives it instead of its processors, one for one.
    local camp = storage.story.places.camp
    if camp and camp.entity.valid then
      local inventory = camp.entity.get_inventory(defines.inventory.chest)
      if inventory then
        local count = math.min(inventory.get_item_count(OLD_CAMP_ITEM), OLD_CAMP_COUNT)
        if count > 0 then
          local removed = inventory.remove({ name = OLD_CAMP_ITEM, count = count })
          if removed > 0 then
            local inserted = inventory.insert({ name = cfg.CIRCLES[1].part, count = removed })
            if inserted < removed then
              inventory.insert({ name = OLD_CAMP_ITEM, count = removed - inserted })
            end
          end
        end
      end
    end
    migrated["camp-parts"] = true
  end
end

return M
