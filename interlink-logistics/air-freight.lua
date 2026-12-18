local auto=require("auto-orders")
local orders=require("air-orders")
local limits=require("dispatch-limits")
local M={name="district-solid-airport",large="district-large-airport",supply_box="district-air-supply"}
local motion=require("air-motion")
local fuel=require("air-fuel")
local function distance(a,b)
  local x,y=a.x-b.x,a.y-b.y
  return math.sqrt(x*x+y*y)
end
local function inv(e) return e.get_inventory(defines.inventory.chest) end
local function total(inventory,name)
  local n=0
  for _,v in ipairs(inventory.get_contents()) do if v.name==name then n=n+v.count end end
  return n
end
local function set_status(e,key,diode)
  e.custom_status={diode=defines.entity_status_diode[diode],label={"district-freight.air-"..key}}
end
local bay_offsets={{-2.53,-1.75},{0.97,-1.75},{-2.53,1.75},{0.97,1.75}}
local function flight_key(id,slot)
  if slot==1 then return id end
  return id.."/"..slot
end
local function idle_slots(port)
  local e=port.entity
  local capacity=e.name==M.large and 4 or 1
  local slots={}
  for slot=1,capacity do
    if not storage.air_flights[flight_key(e.unit_number,slot)] then slots[#slots+1]=slot end
  end
  return slots
end
local function traffic(port,idle,needs_fuel)
  local e=port.entity
  if e.name==M.large then
    local key=needs_fuel and "air-traffic-fuel" or "air-traffic"
    e.custom_status={diode=defines.entity_status_diode[needs_fuel and "yellow" or "green"],
      label={"district-freight."..key,tostring(4-idle)}}
  elseif idle==0 then set_status(e,"flying","green")
  elseif needs_fuel then set_status(e,"fuel","yellow")
  else set_status(e,"idle","green") end
end
local function park(port,slot)
  local e=port.entity
  -- Small airfields keep their original saved sprite reference.
  local apron=port.aprons or port
  local index=port.aprons and slot or "parked"
  if not (apron[index] and apron[index].valid) then
    local offset=port.aprons and bay_offsets[slot] or {-1.12,0}
    apron[index]=rendering.draw_sprite{sprite="district-parked-plane",surface=e.surface,
      target={entity=e,offset=offset},render_layer="air-object"}
  end
end
function M.add(e)
  storage.airports=storage.airports or {}
  if storage.airports[e.unit_number] then return end
  -- The native burner is a filtered loading bay. Only the dispatch code spends fuel.
  e.disabled_by_script=true
  local port={entity=e}
  storage.airports[e.unit_number]=port
  storage.air_flights=storage.air_flights or {}
  if e.name==M.large then port.aprons={} end
  local slots=idle_slots(port)
  for _,slot in ipairs(slots) do park(port,slot) end
  traffic(port,#slots,false)
end
function M.rebuild()
  for _,s in pairs(game.surfaces) do
    for _,e in pairs(s.find_entities_filtered{name={M.name,M.large}}) do M.add(e) end
  end
end
local function same_network(e,f)
  return e.valid and e.surface==f.surface and e.force==f.force
end
local function supplies(d,item)
  for i,name in pairs(d.filters or {}) do
    if name==item and limits.limit(d,i)>0 then return true end
  end
  return false
end
local function wants(f)
  local d=same_network(f.dest,f) and orders.depot(f.dest)
  if not d then return false end
  if orders.contains(d.orders,f.name) then
    return total(inv(f.dest),f.name)+f.size<=orders.target(d,f.name)*f.size
  end
  if not (f.auto_key and d.auto_enabled) then return false end
  auto.ensure(d)
  local r=d.auto_inputs[f.auto_key]
  if not r then return false end
  local inventory=inv(f.dest)
  local count=r.quality and inventory.get_item_count{name=f.name,quality=r.quality} or total(inventory,f.name)
  return count<r.target

end
local function leg(f,phase,from,to,tick)
  if f.visual and f.visual.valid then f.visual.destroy() end
  f.phase=phase
  f.position={x=to.x,y=to.y}
  motion.start(f,from,tick)
end

-- Load a physical stack. The native inventory merges compatible fragments,
-- preserving item quality, durability and other stack data.
local function load(f)
  if not wants(f) then return false end
  if f.source.name~=M.supply_box then
    local d=storage.depots[f.source_id]
    if not (d and supplies(d,f.name)) then return false end
  end
  local source=inv(f.source)
  if source.get_item_count{name=f.name,quality=f.quality}<f.size then return false end
  for pass=1,2 do
    for i=1,#source do
      local v=source[i]
      if v.valid_for_read and v.name==f.name and v.quality.name==f.quality and v.count==f.size then
        f.cargo=game.create_inventory(1)
        if f.cargo[1].swap_stack(v) then return true end
        f.cargo.destroy();f.cargo=nil
        return false
      end
    end
    if pass==1 then source.sort_and_merge() end
  end
  return false
end

-- Commit a full delivery only. For split stacks, let the engine dry-run the
-- merges first so incompatible metadata cannot cause half a delivery.
local function unload(entity,stack)
  local dest=inv(entity)
  local spec={name=stack.name,quality=stack.quality.name}
  if dest.get_insertable_count(spec)<stack.count then return false end
  local partial={}
  for i=1,math.min(#dest,dest.get_bar()-1) do
    local filter=dest.get_filter(i)
    if not filter or filter.name==stack.name then
      local slot=dest[i]
      if not slot.valid_for_read then
        if slot.swap_stack(stack) then return true end
      elseif slot.name==stack.name and slot.quality==stack.quality and slot.count<slot.prototype.stack_size then
        partial[#partial+1]=i
      end
    end
  end
  if #partial==0 then return false end
  local scratch=game.create_inventory(2)
  scratch[1].set_stack(stack)
  for _,i in ipairs(partial) do
    scratch[2].set_stack(dest[i])
    scratch[2].transfer_stack(scratch[1])
    if not scratch[1].valid_for_read then break end
  end
  local fits=not scratch[1].valid_for_read
  scratch.destroy()
  if fits then
    for _,i in ipairs(partial) do
      dest[i].transfer_stack(stack)
      if not stack.valid_for_read then return true end
    end
  end
  return false
end
local function home_position(f)
  if f.home.valid and f.home.surface==f.surface then return f.home.position end
  return f.base
end
local function finish(id,f)
  if f.visual and f.visual.valid then f.visual.destroy() end
  if f.cargo and f.cargo.valid then
    if f.surface.valid and f.cargo[1].valid_for_read then
      f.surface.spill_item_stack{position=home_position(f),stack=f.cargo[1],enable_looted=true,
        allow_belts=false,drop_full_stack=true,use_start_position_on_failure=true}
    end
    f.cargo.destroy()
  end
  storage.air_flights[id]=nil
  local port=f.home.valid and storage.airports[f.home.unit_number]
  if port then
    park(port,f.slot or 1)
    traffic(port,#idle_slots(port),false)
  end
end
local function advance(id,f,tick)
  if not f.surface.valid or not f.force.valid then finish(id,f);return end
  if motion.in_transit(f,tick) then return end
  local pos=f.position
  if f.phase=="pickup" then
    if same_network(f.source,f) and distance(pos,f.source.position)<0.1 and load(f) then
      leg(f,"deliver",pos,f.dest.position,tick);return
    end
  elseif f.phase=="deliver" then
    local stack=f.cargo[1]
    if stack.valid_for_read then
      if stack.name==f.name and stack.count==f.size and wants(f) and distance(pos,f.dest.position)<0.1 and unload(f.dest,stack) then
        f.cargo.destroy();f.cargo=nil
      elseif same_network(f.source,f) then
        leg(f,"restore",pos,f.source.position,tick);return
      end
    end
  elseif f.phase=="restore" then
    if same_network(f.source,f) and distance(pos,f.source.position)<0.1 and f.cargo[1].valid_for_read then
      unload(f.source,f.cargo[1])
    end
  elseif f.phase=="home" then
    finish(id,f);return
  end
  leg(f,"home",pos,home_position(f),tick)
end

local function used(t,id,key)
  return t[id] and t[id][key] or 0
end
local function reserve(t,id,key,n)
  t[id]=t[id] or {}
  t[id][key]=(t[id][key] or 0)+n
end
local function book(incoming,id,name,quality,n)
  reserve(incoming,id,name,n)
  reserve(incoming,id,auto.key(name,quality),n)
end
local function reservations()
  local incoming,outgoing={},{}
  for _,f in pairs(storage.air_flights) do
    if f.phase=="deliver" or f.phase=="pickup" then book(incoming,f.dest_id,f.name,f.quality,f.size) end
    if f.phase=="pickup" then reserve(outgoing,f.source_id,f.name.."/"..f.quality,f.size) end
  end
  return incoming,outgoing
end
local function add_offers(m,source,dispatch)
  local id,pos=source.unit_number,source.position
  for _,v in ipairs(inv(source).get_contents()) do
    if v.count>=prototypes.item[v.name].stack_size and (not dispatch or supplies(dispatch,v.name)) then
      local offers=m.offers[v.name] or {}
      m.offers[v.name]=offers
      offers[#offers+1]={source=source,id=id,pos=pos,key=auto.key(v.name,v.quality),quality=v.quality,count=v.count}
    end
  end
end

local function add_requests(m,d)
  if not d then return end
  auto.ensure(d)
  if not (next(d.orders or {}) or next(d.auto_inputs or {})) then return end
  local counts={}
  for _,v in ipairs(inv(d.entity).get_contents()) do
    counts[v.name]=(counts[v.name] or 0)+v.count
    counts[auto.key(v.name,v.quality)]=v.count
  end
  for k,r in pairs(d.auto_inputs or {}) do
    if not orders.contains(d.orders,r.name) then
      local count_key=r.quality and k or r.name
      local count=counts[count_key] or 0
      if count<r.target then
        m.requests[#m.requests+1]={dest=d.entity,depot=d,name=r.name,size=prototypes.item[r.name].stack_size,
          count=count,auto_key=k,flow=r,count_key=count_key}
      end
    end
  end
  for _,name in pairs(d.orders or {}) do
    local size=prototypes.item[name].stack_size
    local target=orders.target(d,name)*size
    if (counts[name] or 0)+size<=target then
      m.requests[#m.requests+1]={dest=d.entity,name=name,size=size,target=target,count=counts[name] or 0}
    end
  end
end

-- Inventory snapshots are shared by all idle airports on the same surface and force.
local function market(airport)
  local m={offers={},requests={}}
  local dispatches={}
  for _,h in pairs(storage.centers) do
    local e=h.entity
    if e.valid and e.surface==airport.surface and e.force==airport.force then
      local left,right=h["district-turnover"],h["district-dispatch"]
      if left and left.valid and right and right.valid then
        local l,r=storage.depots[left.unit_number],storage.depots[right.unit_number]
        add_requests(m,l)
        if r and next(r.filters) then
          dispatches[#dispatches+1]=r
        end
      end
    end
  end
  for _,d in pairs(storage.air_requesters) do
    if same_network(d.entity,airport) then add_requests(m,d) end
  end
  if #m.requests>0 then
    for _,r in ipairs(dispatches) do add_offers(m,r.entity,r) end
    for _,box in pairs(storage.air_suppliers or {}) do
      if same_network(box,airport) then add_offers(m,box) end
    end
  end
  return m
end
local function launch(port,slot,req,offer,tick)
  local home=port.entity
  local id=flight_key(home.unit_number,slot)
  local f={slot=slot,home=home,base=home.position,source=offer.source,source_id=offer.source.unit_number,
    dest=req.dest,dest_id=req.dest.unit_number,auto_key=req.auto_key,name=req.name,size=req.size,quality=offer.quality,
    surface=home.surface,force=home.force}
  storage.air_flights[id]=f
  local sprite=port.aprons and port.aprons[slot] or port.parked
  if sprite and sprite.valid then sprite.destroy() end
  leg(f,"pickup",home.position,offer.source.position,tick)
end
-- One heap entry per feasible source/order pair. Its lower bound is twice
-- the source-to-destination distance, by the triangle inequality.
local function earlier(a,b)
  if a.length~=b.length then return a.length<b.length end
  if a.priority~=b.priority then return a.priority<b.priority end
  return a.sequence<b.sequence
end

local function push(heap,lane)
  local i=#heap+1
  while i>1 do
    local parent=math.floor(i/2)
    if not earlier(lane,heap[parent]) then break end
    heap[i]=heap[parent]
    i=parent
  end
  heap[i]=lane
end

local function pop(heap)
  local first=heap[1]
  local last=table.remove(heap)
  if #heap==0 then return first end
  local i=1
  while i*2<=#heap do
    local child=i*2
    if child<#heap and earlier(heap[child+1],heap[child]) then child=child+1 end
    if not earlier(heap[child],last) then break end
    heap[i]=heap[child]
    i=child
  end
  heap[i]=last
  return first
end

-- All launches in this dispatch round precede physical pickup/delivery.
-- Snapshot insertable space once per item/quality and subtract reservations.
local function has_room(req,booked)
  local projected=req.count+booked
  if req.flow then return projected<req.flow.target end
  return projected+req.size<=req.target
end

local function available(lane,incoming,outgoing)
  local r,o=lane.request,lane.offer
  return has_room(r,used(incoming,r.id,r.count_key or r.name))
    and o.count-used(outgoing,o.id,o.key)>=r.size
    and lane.capacity-used(incoming,r.id,r.name)>=r.size
end

local function make_lanes(m,incoming,outgoing,cursor)
  local heap={}
  for i,r in ipairs(m.requests) do
    r.index=i
    r.id=r.dest.unit_number
    if has_room(r,used(incoming,r.id,r.count_key or r.name)) then
      local capacities={}
      local inventory=inv(r.dest)
      r.pos=r.dest.position
      for _,o in ipairs(m.offers[r.name] or {}) do
        local allowed=not r.flow or ((not r.flow.quality or r.flow.quality==o.quality)
          and storage.station_parts[o.id]~=r.depot.center)
        if allowed and o.count-used(outgoing,o.id,o.key)>=r.size then
          local free=capacities[o.quality]
          if free==nil then
            free=inventory.get_insertable_count{name=r.name,quality=o.quality}
            capacities[o.quality]=free
          end
          if free-used(incoming,r.id,r.name)>=r.size then
            local leg=distance(o.pos,r.pos)
            push(heap,{request=r,offer=o,capacity=free,leg=leg,length=2*leg,
              priority=(i-cursor-1)%#m.requests,sequence=#heap+1})
          end
        end
      end
    end
  end
  return heap
end

-- Only occupied chunks participate. Actual airport extents give a tighter
-- lower bound than the edges of the whole 32-tile square.
local function index_airports(group)
  local rows,cells={},{}
  for i,plane in ipairs(group.planes) do
    local x,y=plane.pos.x,plane.pos.y
    local cx,cy=math.floor(x/32),math.floor(y/32)
    local row=rows[cx]
    if not row then row={};rows[cx]=row end
    local c=row[cy]
    if not c then
      c={left=x,right=x,top=y,bottom=y,planes={},distances={},idle=0}
      row[cy]=c
      cells[#cells+1]=c
    end
    c.left=math.min(c.left,x);c.right=math.max(c.right,x)
    c.top=math.min(c.top,y);c.bottom=math.max(c.bottom,y)
    c.planes[#c.planes+1]=i
    c.idle=c.idle+1
  end
  return cells
end

local function cell_distance(cell,endpoint)
  local id=endpoint.id
  local d=cell.distances[id]
  if d then return d end
  local p=endpoint.pos
  local dx=math.max(0,cell.left-p.x,p.x-cell.right)
  local dy=math.max(0,cell.top-p.y,p.y-cell.bottom)
  d=math.sqrt(dx*dx+dy*dy)
  cell.distances[id]=d
  return d
end

local function plane_distance(plane,endpoint)
  local d=plane.distances[endpoint.id]
  if not d then
    d=distance(plane.pos,endpoint.pos)
    plane.distances[endpoint.id]=d
  end
  return d
end

local function expand_cells(heap,lane,cells)
  for _,cell in ipairs(cells) do
    if cell.idle>0 then
      local home_legs=cell_distance(cell,lane.offer)+cell_distance(cell,lane.request)
      local bound=lane.leg+math.max(lane.leg,home_legs)
      push(heap,{request=lane.request,offer=lane.offer,capacity=lane.capacity,leg=lane.leg,
        priority=lane.priority,sequence=lane.sequence,cell=cell,length=bound})
    end
  end
end

local function rank_airports(group,lane)
  local lengths,ranked={},{}
  for _,i in ipairs(lane.cell.planes) do
    local plane=group.planes[i]
    if not plane.busy then
      local length=plane_distance(plane,lane.offer)+lane.leg+plane_distance(plane,lane.request)
      if plane.range>=length then
        lengths[i]=length
        ranked[#ranked+1]=i
      else plane.needs_fuel=true end
    end
  end
  -- Cheapest at the end so occupied airports can be discarded in O(1).
  table.sort(ranked,function(a,b)
    if lengths[a]==lengths[b] then return group.planes[a].id>group.planes[b].id end
    return lengths[a]>lengths[b]
  end)
  lane.airports=ranked
  lane.lengths=lengths
end

local function match_group(group,incoming,outgoing,tick)
  local m=market(group.planes[1].port.entity)
  -- Rotate equally short orders between dispatch rounds.
  local cursors=storage.air_dispatch_cursors
  if not cursors then cursors={};storage.air_dispatch_cursors=cursors end
  local heap=make_lanes(m,incoming,outgoing,cursors[group.key] or 0)
  local cells=#heap>0 and index_airports(group)
  local served_priority=#m.requests
  local idle=#group.planes
  while idle>0 and #heap>0 do
    local lane=pop(heap)
    local feasible=available(lane,incoming,outgoing)
    if feasible and not lane.cell and #cells>1 then
      expand_cells(heap,lane,cells)
    elseif feasible and (not lane.cell or lane.cell.idle>0) then
      lane.cell=lane.cell or cells[1]
      if not lane.airports then rank_airports(group,lane) end
      local ranks=lane.airports
      while #ranks>0 do
        local i=ranks[#ranks]
        local candidate=group.planes[i]
        if not candidate.busy then
          if candidate.range>=lane.lengths[i] then break end
          candidate.needs_fuel=true
        end
        ranks[#ranks]=nil
      end
      local i=ranks[#ranks]
      if i then
        lane.length=lane.lengths[i]
        -- All other keys are lower bounds. Dispatch only if none can beat us.
        if not heap[1] or not earlier(heap[1],lane) then
          local r,o=lane.request,lane.offer
          local plane=group.planes[i]
          plane.range=fuel.pay(plane.port,lane.length)
          book(incoming,r.id,r.name,o.quality,r.size)
          reserve(outgoing,o.id,o.key,r.size)
          launch(plane.port,table.remove(plane.slots),r,o,tick)
          cursors[group.key]=r.index
          lane.priority=served_priority
          served_priority=served_priority+1
          if #plane.slots==0 then
            plane.busy=true
            lane.cell.idle=lane.cell.idle-1
            ranks[#ranks]=nil
            idle=idle-1
          end
        end
        if idle>0 and #ranks>0 and available(lane,incoming,outgoing) then push(heap,lane) end
      end
    end
  end
  for _,plane in ipairs(group.planes) do
    local short=not plane.busy and plane.needs_fuel
    if short then fuel.make_room(plane.port) end
    traffic(plane.port,#plane.slots,short)
  end
end

function M.tick(tick)
  if not storage.airports then return end
  storage.air_flights=storage.air_flights or {}
  for id,f in pairs(storage.air_flights) do advance(id,f,tick) end
  if tick%60~=0 then return end
  local groups={}
  for id,port in pairs(storage.airports) do
    local e=port.entity
    if not e.valid then storage.airports[id]=nil
    else
      local range=fuel.prepare(port)
      local slots=idle_slots(port)
      if #slots>0 then
        if range<=0 then traffic(port,#slots,true)
        else
          local key=e.surface.index.."/"..e.force.index
          local group=groups[key]
          if not group then group={key=key,planes={}};groups[key]=group end
          local planes=group.planes
          planes[#planes+1]={port=port,id=id,pos=e.position,range=range,distances={},slots=slots}
        end
      end
    end
  end
  if not next(groups) then return end
  local incoming,outgoing=reservations()
  for _,group in pairs(groups) do match_group(group,incoming,outgoing,tick) end
end
return M
