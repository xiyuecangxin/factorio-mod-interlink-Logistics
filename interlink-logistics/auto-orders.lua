local M={}
local coverage_ticks=10*60
local reserve_multiplier=2
local wire=defines.wire_connector_id
local origin=defines.wire_origin.script
M.counter="district-receipts-counter"

local function key(name,quality)
  return name.."/"..(quality or "*")
end
M.key=key

-- Pulses count pickups. Subtract the load still in each hand to count deliveries.
-- The circuit integrates the pulses natively between district refreshes.
local function hand(t,arm,sign)
  local held=arm.held_stack
  if held.valid_for_read then
    local k=key(held.name,held.quality.name)
    t[k]=(t[k] or 0)+sign*held.count
  end
end

function M.attach(d,link)
  local meter=d.receipts
  if not (meter and meter.entity.valid and link.collecting and link.arm.valid) then return end
  local arm=link.arm
  local source=arm.get_wire_connector(wire.circuit_red,true)
  local input=meter.entity.get_wire_connector(wire.combinator_input_red,true)
  if not source.connect_to(input,false,origin) then return end
  local behavior=arm.get_or_create_control_behavior()
  behavior.circuit_enable_disable=false
  behavior.circuit_read_hand_contents=true
  behavior.circuit_hand_read_mode=defines.control_behavior.inserter.hand_read_mode.pulse
  link.metered=true
  hand(meter.offset,arm,1)
end

function M.detach(d,link)
  if d.receipts and link.metered and link.arm.valid then hand(d.receipts.offset,link.arm,-1) end
  link.metered=nil
end

function M.clear(d)
  if d.receipts then
    if d.receipts.entity.valid then d.receipts.entity.destroy() end
    for _,link in pairs(d.links or {}) do
      if link.metered and link.arm.valid then
        link.arm.get_or_create_control_behavior().circuit_read_hand_contents=false
      end
      link.metered=nil
    end
  end
  d.receipts=nil
  d.auto_inputs=nil
  d.auto_refresh=nil
  d.stock_dirty=true
end

local function install(d)
  local box=d.entity
  local e=box.surface.create_entity{name=M.counter,position=box.position,force=box.force,create_build_effect_smoke=false}
  e.destructible=false
  e.operable=false
  local each={type="virtual",name="signal-each"}
  e.get_or_create_control_behavior().parameters={first_signal=each,operation="+",second_constant=0,output_signal=each}
  local output=e.get_wire_connector(wire.combinator_output_green,true)
  output.connect_to(e.get_wire_connector(wire.combinator_input_green,true),false,origin)
  d.receipts={entity=e,tick=game.tick,previous={},offset={},rates={}}
  for _,link in pairs(d.links) do M.attach(d,link) end
end

local function sample(d)
  local m=d.receipts
  local elapsed=game.tick-m.tick
  if elapsed<240 then return end
  local now={}
  for _,s in ipairs(m.entity.get_signals(wire.combinator_output_green) or {}) do
    if (s.signal.type or "item")=="item" then now[key(s.signal.name,s.signal.quality or "normal")]=s.count end
  end
  for k,n in pairs(m.offset) do now[k]=(now[k] or 0)+n end
  for _,link in pairs(d.links) do
    if link.metered and link.arm.valid then hand(now,link.arm,-1) end
  end
  local rates={}
  for k,n in pairs(now) do
    local delta=(n-(m.previous[k] or 0))%4294967296
    -- The output lags pickups by one tick. A negative boundary difference
    -- is at most the hand load and is never a real counter rollover.
    if delta>0 and delta<2147483648 then rates[k]=delta/elapsed end
  end
  m.previous=now
  m.rates=rates
  m.tick=game.tick
end

local function add(inputs,name,quality,amount,cycles)
  local k=key(name,quality)
  local r=inputs[k] or {name=name,quality=quality,batch=0,rate=0}
  inputs[k]=r
  r.batch=r.batch+amount
  r.rate=r.rate+amount*cycles
end

local function machine_inputs(inputs,m,d,id)
  if not m.valid or m.type=="asteroid-collector" or not m.active then return end
  if m.type=="lab" then
    local tech=m.force.current_research
    local record=d.recipe_members[id]
    if not (tech and record and record.research==tech.name and next(record.packs)) then return end
    local speed=m.prototype.get_researching_speed(m.quality)*(1+m.speed_bonus)*(1+m.force.laboratory_speed_modifier)
    local drain=m.prototype.science_pack_drain_rate_percent/100
    for _,ingredient in ipairs(tech.research_unit_ingredients) do
      add(inputs,ingredient.name,nil,ingredient.amount,speed*drain/math.max(1,tech.research_unit_energy))
    end
    return
  end
  local recipe,quality=m.get_recipe()
  if not recipe and m.type=="furnace" then
    local prev=m.previous_recipe
    if prev then recipe=prototypes.recipe[prev.name];quality=prev.quality end
  end
  if not recipe then return end
  local cycles=m.crafting_speed/(60*recipe.energy)
  local q=type(quality)=="string" and quality or (quality and quality.name) or "normal"
  for _,v in ipairs(recipe.ingredients) do
    if v.type=="item" then add(inputs,v.name,q,v.amount,cycles) end
  end
end

function M.refresh(d)
  if not d.auto_enabled then return end
  if not (d.receipts and d.receipts.entity.valid) then install(d) end
  sample(d)
  local inputs={}
  for id,m in pairs(d.members) do machine_inputs(inputs,m,d,id) end
  local capacity=#d.entity.get_inventory(defines.inventory.chest)
  for _,r in pairs(inputs) do
    local received=0
    if r.quality then received=d.receipts.rates[key(r.name,r.quality)] or 0
    else
      for k,n in pairs(d.receipts.rates) do
        if k:sub(1,#r.name+1)==r.name.."/" then received=received+n end
      end
    end
    r.rate=math.max(0,r.rate-received)
    local old=d.auto_inputs and d.auto_inputs[key(r.name,r.quality)]
    r.target=math.ceil((r.batch+r.rate*coverage_ticks)*reserve_multiplier)
    local stack=prototypes.item[r.name].stack_size
    -- A partial deficit can still receive a full stack on the last flight.
    r.space=math.min(capacity,math.ceil((r.target+stack-1)/stack))
    if not old or r.space~=old.space then d.stock_dirty=true end
  end
  for k,old in pairs(d.auto_inputs or {}) do
    if old.space>0 and not inputs[k] then d.stock_dirty=true end
  end
  d.auto_inputs=inputs
  d.auto_refresh=game.tick
end

function M.ensure(d)
  if d.auto_enabled and (not d.auto_refresh or game.tick-d.auto_refresh>=330) then M.refresh(d) end
end

function M.set(d,enabled)
  if d.entity.name~="district-turnover" then return end
  if enabled then
    d.auto_enabled=true
    M.refresh(d)
  else
    d.auto_enabled=nil
    M.clear(d)
  end
end

return M
