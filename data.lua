-- The custom event other mods subscribe to (README.md, "Remote API"). It is made here and not in prototypes/init.lua, which
-- razi-protocol runs from its own data-final-fixes: the event belongs to nexus-bosses in every mod set.
local cfg = require("lib.nb_data")

data:extend({ { type = "custom-event", name = cfg.BOSS_DEFEATED_EVENT } })
