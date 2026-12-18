for _,force in pairs(game.forces) do
  if force.technologies["district-distribution"].researched then
    force.recipes["district-air-supply"].enabled=true
    force.recipes["district-air-request"].enabled=true
  end
end
