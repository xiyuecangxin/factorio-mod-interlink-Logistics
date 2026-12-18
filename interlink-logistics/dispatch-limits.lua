local M={default=5,max=256}
local filter_count=require("filter-count")
local locked="district-reserved-slot"

function M.limit(d,i)
  return d.stack_limits and d.stack_limits[i] or M.default
end

function M.parse(value)
  local n=tonumber(value)
  if not n or n~=n then return nil end
  return math.max(0,math.min(M.max,math.floor(n)))
end

-- Native inventory filters enforce shared capacity for every incoming inserter.
-- Leave existing goods in place when the player lowers or removes a limit.
function M.assign(d)
  local inv=d.entity.get_inventory(defines.inventory.chest)
  local slots,occupied,limits,free={},{},{},{}
  local bar=inv.get_bar()
  for i=1,filter_count do
    local name=d.filters[i]
    if name then limits[name]=M.limit(d,i) end
  end
  for i=1,#inv do
    local stack=inv[i]
    if stack.valid_for_read then
      local name=stack.name
      slots[i]=name
      occupied[name]=(occupied[name] or 0)+1
    elseif i<bar then
      free[#free+1]=i
    end
  end
  d.retry_dispatch_slots=nil
  for i,name in pairs(slots) do
    if occupied[name]>(limits[name] or 0) then
      slots[i]=locked
      d.retry_dispatch_slots=true
    end
  end
  -- Allocate one slot at a time per selected item if requests exceed capacity.
  local next_free=1
  for round=1,M.max do
    local pending=false
    for i=1,filter_count do
      local name=d.filters[i]
      if name and limits[name]>=round then
        pending=true
        if (occupied[name] or 0)<round then
          local slot=free[next_free]
          if not slot then break end
          slots[slot]=name
          next_free=next_free+1
          occupied[name]=(occupied[name] or 0)+1
        end
      end
    end
    if not pending or not free[next_free] then break end
  end
  for i=1,#inv do
    local name=slots[i] or locked
    local f=inv.get_filter(i)
    if not f or f.name~=name or f.quality~="normal" or f.comparator~="≥" then
      inv.set_filter(i,{name=name,quality="normal",comparator="≥"})
    end
  end
end

return M
