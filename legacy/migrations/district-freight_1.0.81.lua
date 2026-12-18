-- The native entity type change gives each existing airfield a new unit number.
-- Keep paid flights, including the actual item stacks already in the air.
local flights = storage.air_flights or {}
local moved = {}
for old_id, flight in pairs(flights) do
  local home = flight.home
  if not home.valid and flight.surface.valid and (storage.airports or {})[old_id] then
    home = flight.surface.find_entity("district-solid-airport", flight.base)
  end
  if home and home.valid and home.force == flight.force and home.unit_number ~= old_id
      and not moved[home.unit_number] and not flights[home.unit_number] then
    flight.home = home
    moved[home.unit_number] = flight
    flights[old_id] = nil
  end
end
for id, flight in pairs(moved) do flights[id] = flight end
for id, port in pairs(storage.airports or {}) do
  if not port.entity.valid or port.entity.unit_number ~= id then
    if port.parked and port.parked.valid then port.parked.destroy() end
    storage.airports[id] = nil
  end
end
