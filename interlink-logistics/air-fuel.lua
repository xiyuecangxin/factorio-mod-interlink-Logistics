local M = {}
-- Preserve the saved balance in units of 1/500 of a solid fuel block.
local units_per_block = 500
local reference_distance = 500

-- The native burner exposes its result slot to inserters. Stage a small
-- outgoing buffer, leaving one block in the input for this aircraft.
local output_target = 4
local function solid_count(slot)
  if slot.valid_for_read and slot.name == "solid-fuel" then return slot.count end
  return 0
end

-- Invert the trip cost once per airport so route ranking only compares distances.
local function flight_range(port, blocks)
  local available = blocks + (port.fuel_credit or 0) / units_per_block
  return reference_distance * available * available
end

function M.prepare(port)
  local input = port.entity.get_fuel_inventory()[1]
  local output = port.entity.get_burnt_result_inventory()[1]
  local loaded, staged = solid_count(input), solid_count(output)
  if loaded > 1 and staged < output_target then
    output.transfer_stack(input, math.min(loaded - 1, output_target - staged))
  end
  return flight_range(port, loaded + staged)
end

-- A long trip may require more fuel than an inserter will put in a burner.
function M.make_room(port)
  local input = port.entity.get_fuel_inventory()[1]
  local loaded = solid_count(input)
  if loaded > 1 then
    port.entity.get_burnt_result_inventory()[1].transfer_stack(input, loaded - 1)
  end
end

local function take(inventory, blocks)
  local slot = inventory[1]
  if blocks == 0 or not slot.valid_for_read or slot.name ~= "solid-fuel" then return blocks end
  local n = math.min(blocks, slot.count)
  slot.count = slot.count - n
  return blocks - n
end

function M.pay(port, distance)
  local cost = math.sqrt(distance / reference_distance) * units_per_block
  local credit = port.fuel_credit or 0
  local blocks = math.max(0, math.ceil((cost - credit) / units_per_block))
  local output = port.entity.get_burnt_result_inventory()
  local input = port.entity.get_fuel_inventory()
  local remaining = take(output, blocks)
  take(input, remaining)
  port.fuel_credit = credit + blocks * units_per_block - cost
  return flight_range(port, solid_count(input[1]) + solid_count(output[1]))
end

return M
