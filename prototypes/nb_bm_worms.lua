-- Big Monsters gives two of its worms an autoplace. Planets that list their entities leave them out, but a surface whose
-- map settings treat missing entities as default (Nauvis of a map made in the map generator window) places them in
-- every new enemy base. Big Monsters is here only for the prototypes of the bosses, its monsters stay off the planets,
-- so these worms are never placed by the map generator. Before nb_nexus: the zero override of Nexus covers only the
-- prototypes that still have an autoplace.

local WORMS = { "maf-behemoth-worm-turret", "bm-worm-boss-acid-shooter" }

for _, name in ipairs(WORMS) do
  local worm = data.raw.turret[name]
  if worm and worm.autoplace then
    worm.autoplace = nil
    log("[nexus-bosses] " .. name .. " of Big Monsters: autoplace removed, the map generator does not place it")
  end
end
