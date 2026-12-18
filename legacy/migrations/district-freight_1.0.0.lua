-- The prototype exposed all eight recipes from the start. Reconcile only these
-- recipes with each force's research; placed entities and freight stay intact.
local recipes = {
  ["district-long-haul"] = {"district-line-in-1","district-line-out-1"},
  ["logistics-2"] = {"district-line-in-2","district-line-out-2"},
  ["logistics-3"] = {"district-line-in-3","district-line-out-3"},
  ["district-distribution"] = {"district-supply","district-collect"}
}
for _,force in pairs(game.forces) do
  for tech,names in pairs(recipes) do
    for _,name in ipairs(names) do
      if force.recipes[name] then force.recipes[name].enabled = force.technologies[tech].researched end
    end
  end
end
