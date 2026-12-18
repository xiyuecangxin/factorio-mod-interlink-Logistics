for _,force in pairs(game.forces) do
  if force.technologies["district-air-freight"].researched then
    force.recipes["district-air-supply"].enabled=true
  end
end
