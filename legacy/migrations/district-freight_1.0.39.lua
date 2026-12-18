for _,force in pairs(game.forces) do
  if force.technologies["district-long-haul"].researched then force.recipes["district-pipe-port"].enabled=true end
end
