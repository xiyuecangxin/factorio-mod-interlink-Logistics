local M={}
local locked="district-reserved-slot"
local function adjust(d,names,delta)
  d.stock_dirty=true
  for name in pairs(names) do
    local count=(d.demand[name] or 0)+delta
    d.demand[name]=count>0 and count or nil
  end
end

function M.order_target(d,name)
  return (d.order_targets and d.order_targets[name]) or 2
end

function M.reset(d)
  for slot,name in pairs(d.orders or {}) do if not prototypes.item[name] then d.orders[slot]=nil end end
  d.stock_dirty=true
  for name in pairs(d.order_targets or {}) do if not prototypes.item[name] then d.order_targets[name]=nil end end
  d.recipe_members={}
  d.demand={}
end

function M.remove(d,id)
  local old=d.recipe_members[id]
  if old then adjust(d,old.items,-1);d.recipe_members[id]=nil end
end

-- Every collector can catch these chunks. Resolve the possible item drops
-- once so slots are already available when the first chunk arrives.
local chunk_items
function M.collector_products()
  if not chunk_items then
    chunk_items={}
    for _,chunk in pairs(prototypes.asteroid_chunk) do
      for _,product in ipairs(chunk.mineable_properties.products or {}) do
        if product.type=="item" then chunk_items[product.name]=true end
      end
    end
  end
  return chunk_items
end

function M.observe(d,m)
  local id=m.unit_number
  if m.type=="asteroid-collector" then
    if not d.recipe_members[id] then
      local items=M.collector_products()
      d.recipe_members[id]={items=items}
      adjust(d,items,1)
    end
    return
  end
  if m.type=="lab" then
    local research=m.force.current_research
    local old=d.recipe_members[id]
    if (old and old.research)==(research and research.name) then return end
    M.remove(d,id)
    if not research then return end
    local accepted,items,packs={},{},{}
    for _,name in ipairs(m.prototype.lab_inputs) do accepted[name]=true end
    for _,ingredient in ipairs(research.research_unit_ingredients) do
      if not accepted[ingredient.name] then
        -- This lab cannot run this project. Do not send it a partial set.
        items={};packs={};break
      end
      items[ingredient.name]=true
      packs[#packs+1]=ingredient.name
    end
    d.recipe_members[id]={research=research.name,items=items,packs=packs}
    adjust(d,items,1)
    return
  end
  local recipe=m.get_recipe()
  if not recipe and m.type=="furnace" then
    local previous=m.previous_recipe
    recipe=previous and prototypes.recipe[previous.name]
  end
  local old=d.recipe_members[id]
  if (old and old.recipe)==(recipe and recipe.name) then return end
  M.remove(d,id)
  if not recipe then return end
  local items={}
  for _,ingredient in ipairs(recipe.ingredients) do
    if ingredient.type=="item" then items[ingredient.name]=true end
  end
  if d.entity.name=="district-turnover" then
    for _,product in ipairs(recipe.products) do
      if product.type=="item" then items[product.name]=true end
    end
  end
  d.recipe_members[id]={recipe=recipe.name,items=items}
  adjust(d,items,1)
end

function M.assign(d,force)
  if not (force or d.stock_dirty) then return end
  d.stock_dirty=false
  local inv=d.entity.get_inventory(defines.inventory.chest)
  local size=#inv
  local old=d.slot_names or {}
  local wanted,allocated,slots,free={},{},{},{}
  local actual={}
  local bar=inv.get_bar()
  local manual=d.manual_slots or {}
  d.manual_slots=manual
  for name in pairs(d.demand) do wanted[name]=2 end
  local automatic={}
  for _,r in pairs(d.auto_inputs or {}) do
    automatic[r.name]=(automatic[r.name] or 0)+r.space
  end
  for _,name in pairs(d.orders or {}) do automatic[name]=nil end
  for name,n in pairs(automatic) do wanted[name]=math.max(wanted[name] or 0,math.min(n,size)) end
  for _,name in pairs(d.orders or {}) do
    local target=M.order_target(d,name)
    if target>0 then wanted[name]=math.max(wanted[name] or 0,target) end
  end
  for i=1,size do
    local filter=inv.get_filter(i)
    local name=filter and filter.name
    actual[i]=name
    if old[i] and name~=old[i] then
      manual[i]=(name~=locked and name) or nil
    end
    if manual[i] and prototypes.item[manual[i]] then wanted[manual[i]]=math.max(2,wanted[manual[i]] or 0) else manual[i]=nil end
    local stack=inv[i]
    if stack.valid_for_read then
      slots[i]=stack.name
      allocated[stack.name]=(allocated[stack.name] or 0)+1
    end
  end
  -- A mismatched filter preserves existing cargo and prevents refills.
  for i,name in pairs(slots) do
    if allocated[name]>(wanted[name] or 0) then
      slots[i]=locked
      d.stock_dirty=true
    end
  end
  -- Budget the accessible empty slots before preserving old slot assignments.
  -- A large order must leave room for other items when their demand appears.
  local names,planned={},{}
  local available,max_target=0,0
  for i=1,bar-1 do if not slots[i] then available=available+1 end end
  for name,target in pairs(wanted) do
    names[#names+1]=name
    planned[name]=allocated[name] or 0
    max_target=math.max(max_target,target)
  end
  table.sort(names)
  for round=1,max_target do
    if available==0 then break end
    for _,name in ipairs(names) do
      if available==0 then break end
      if round<=wanted[name] and planned[name]<round then
        planned[name]=planned[name]+1
        available=available-1
      end
    end
  end
  for i=1,bar-1 do
    if not slots[i] then
      local name=actual[i]
      if name and planned[name] and (allocated[name] or 0)<planned[name] then
        slots[i]=name
        allocated[name]=(allocated[name] or 0)+1
      else
        free[#free+1]=i
      end
    end
  end
  local next_free=1
  for _,name in ipairs(names) do
    while (allocated[name] or 0)<planned[name] do
      slots[free[next_free]]=name
      allocated[name]=(allocated[name] or 0)+1
      next_free=next_free+1
    end
  end
  for i=1,size do
    local name=slots[i] or locked
    if actual[i]~=name or not old[i] then
      inv.set_filter(i,{name=name,quality="normal",comparator="≥"})
    end
    slots[i]=name
  end
  d.slot_names=slots
  local missing={}
  for _,name in ipairs(names) do
    if (allocated[name] or 0)<wanted[name] then missing[#missing+1]=name end
  end
  if #missing>0 then d.stock_dirty=true end
  local key=table.concat(missing,",")
  if key~=d.missing_items then
    d.missing_items=key
    if #missing==0 then d.entity.custom_status=nil
    else
      local label={}
      for _,name in ipairs(missing) do label[#label+1]="[item="..name.."]" end
      d.entity.custom_status={diode=defines.entity_status_diode.yellow,label={"district-freight.no-room",table.concat(label)}}
    end
  end
end
return M
