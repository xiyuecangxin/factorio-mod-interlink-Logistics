local station = require("__interlink-logistics__.station-modules")

local function reconnect_arm(arm, target_key, position_key)
  local port = arm[target_key]
  if not port or port.name ~= station.advanced then return end

  local pos = arm[position_key]
  local name = pos.x < port.position.x and station.left or station.right
  local warehouse = port.surface.find_entity(name, pos)
  if warehouse and storage.station_parts and storage.station_parts[warehouse.unit_number] == port.unit_number then
    arm[target_key] = warehouse
  else
    arm[target_key] = nil
  end
end

for _, surface in pairs(game.surfaces) do
  if surface.count_entities_filtered{name=station.advanced, limit=1} > 0 then
    for _, arm in pairs(surface.find_entities_filtered{type="inserter"}) do
      reconnect_arm(arm, "pickup_target", "pickup_position")
      reconnect_arm(arm, "drop_target", "drop_position")
    end
    for _, loader in pairs(surface.find_entities_filtered{type={"loader", "loader-1x1"}}) do
      local port = loader.loader_container
      if port and port.name == station.advanced then loader.update_connections() end
    end
  end
end
