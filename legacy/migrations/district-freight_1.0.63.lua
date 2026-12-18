for _,force in pairs(game.forces) do
  if force.technologies["district-air-freight"].researched then
    force.recipes["district-air-request"].enabled=true
  end
end
