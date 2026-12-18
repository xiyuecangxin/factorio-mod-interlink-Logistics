local auto=require("auto-orders")
local air=require("air-freight")
local orders=require("air-orders")
local station=require("station-modules")
local upgrades=require("line-upgrade")
local endpoints=require("endpoints")
local stock=require("stock")
local dispatch=require("dispatch-limits")
local placement=require("placement")
local views=require("route-views")
local rebuild=require("rebuild")
local depots={station.left,station.right}
local colors={[station.left]={1,0.83,0.18},[station.right]={0.25,0.55,1}}
local belts=endpoints.belts
local function show_belt_length(route)
  local status={diode=defines.entity_status_diode.green,label={"district-freight.belt-length",tostring(route.distance)}}
  route.a.custom_status=status
  route.b.custom_status=status
end
local function is_endpoint(e) return endpoints.is_name(e.name) end
local function set_end_type(e,kind)
  if e.linked_belt_type==kind then return end
  local direction=e.direction
  e.linked_belt_type=kind
  e.direction=direction
end
local function tier(e) return tonumber(e.name:match("(%d)$")) end
local center_view=require("center-view")
local function area(e)
  local p=e.position
  return {{p.x-16,p.y-16},{p.x+16,p.y+16}}
end
local arm_tiers=require("arm-tiers")
local arm_by_name,research_for_arm={},{}
for _,tier in ipairs(arm_tiers) do
  arm_by_name[tier.name]=tier
  if tier.tech then research_for_arm[tier.tech]=true end
end
local function machine_output(machine)
  if machine.type=="asteroid-collector" then
    return machine.get_inventory(defines.inventory.asteroid_collector_output)
  end
  return machine.get_output_inventory()
end
local function unlink_arm(d,id,link,buffer)
  auto.detach(d,link)
  local arm=link.arm
  if arm.valid then
    local held=arm.held_stack
    if held.valid_for_read then
      local source
      if link.collecting then
        if link.machine.valid then source=machine_output(link.machine) end
      elseif d.entity.valid then
        source=d.entity.get_inventory(defines.inventory.chest)
      end
      local returned=source and source.insert(held) or 0
      if returned<held.count then
        held.count=held.count-returned
        local recovered=buffer and buffer.insert(held) or 0
        if recovered<held.count then
          held.count=held.count-recovered
          arm.surface.spill_item_stack{position=arm.pickup_position,stack=held,enable_looted=true,
            allow_belts=false,max_radius=8,use_start_position_on_failure=true}
        end
      end
      held.clear()
    end
    arm.destroy()
  end
  if link.silo_input and link.silo_input.valid then link.silo_input.destroy() end
  d.links[id]=nil
end

local filter_count=require("filter-count")
local function apply_filter(arm,d)
  for i=1,filter_count do
    local name=dispatch.limit(d,i)>0 and d.filters[i]
    arm.set_filter(i,name and {name=name,quality="normal",comparator="≥"} or nil)
  end
  arm.inserter_filter_mode="whitelist"
  arm.use_filters=true
end
local function update_dispatch(d)
  dispatch.assign(d)
  for _,link in pairs(d.links) do
    if link.collecting and link.arm.valid then apply_filter(link.arm,d) end
  end
end
local function arm_positions(box,m,from)
  local b,q=box.position,m.position
  local tip={x=math.floor((b.x+(q.x-b.x)/64)*256+0.5)/256,
             y=math.floor((b.y+(q.y-b.y)/64)*256+0.5)/256}
  if from==box then return tip,q end
  return q,tip
end
local function connect_arm(d,id,m,name,from,to)
  local box=d.entity
  local p,q=arm_positions(box,m,from)
  if p.x==q.x and p.y==q.y then return end
  local pivot=box.position
  local arm=box.surface.create_entity{name=name,force=box.force,position=pivot,create_build_effect_smoke=false}
  if not arm then return end
  arm.destructible=false
  arm.operable=false
  arm.pickup_position=p
  arm.drop_position=q
  local input
  if to.type=="rocket-silo" then
    input=box.surface.create_entity{name="district-silo-input",force=box.force,position=q,create_build_effect_smoke=false}
    if not input then arm.destroy();return end
    input.destructible=false
    input.operable=false
    input.proxy_target_entity=to
    input.proxy_target_inventory=defines.inventory.crafter_input
  end
  arm.pickup_target=from
  arm.drop_target=input or to
  if arm_by_name[name].single then arm.inserter_stack_size_override=1 end
  local collecting=from==m
  if collecting and box.name==station.right then apply_filter(arm,d) end
  d.links[id]={arm=arm,machine=m,silo_input=input,at_depot=true,collecting=collecting}
  if d.receipts then auto.attach(d,d.links[id]) end
end

local machine_types={"assembling-machine","furnace","rocket-silo","lab","asteroid-collector"}
local function is_machine(e)
  return e.type=="assembling-machine" or e.type=="furnace" or e.type=="rocket-silo" or e.type=="lab" or e.type=="asteroid-collector"
end
local function desired_arm(box)
  local technologies=box.force.technologies
  for i=#arm_tiers,2,-1 do
    local tier=arm_tiers[i]
    local tech=technologies[tier.tech]
    if tech and tech.researched and prototypes.entity[tier.name] then return tier.name end
  end
  return arm_tiers[1].name
end
local function sync_direction(d,m,id,from,to)
  local name=d.arm_name
  local p,q=arm_positions(d.entity,m,from)
  local link=d.links[id]
  if link and (not link.arm.valid or not link.at_depot or link.arm.name~=name or
      (to.type=="rocket-silo" and not (link.silo_input and link.silo_input.valid)) or
      link.arm.pickup_target~=from or link.arm.drop_target~=(link.silo_input or to) or
      link.arm.pickup_position.x~=p.x or link.arm.pickup_position.y~=p.y or
      link.arm.drop_position.x~=q.x or link.arm.drop_position.y~=q.y) then
    unlink_arm(d,id,link)
    link=nil
  end
  if not link then connect_arm(d,id,m,name,from,to) end
end
-- A lab is a destination only. Use another native filtered arm if a project
-- needs more pack types than one hand can filter.
local function sync_lab(d,lab)
  local id=lab.unit_number
  local record=d.recipe_members[id]
  local packs=record and record.packs or {}
  local groups=math.ceil(#packs/filter_count)
  d.group_counts=d.group_counts or {}
  for group=1,math.max(groups,d.group_counts[id] or 0) do
    local key=group==1 and id or (id.."/"..group)
    local link=d.links[key]
    if group>groups then
      if link then unlink_arm(d,key,link) end
    else
      if link and link.arm.valid and link.arm.held_stack.valid_for_read
        and not record.items[link.arm.held_stack.name] then unlink_arm(d,key,link) end
      sync_direction(d,lab,key,d.entity,lab)
      link=d.links[key]
      if link and link.lab_research~=record.research then
        for slot=1,filter_count do
          local name=packs[(group-1)*filter_count+slot]
          link.arm.set_filter(slot,name and {name=name,quality="normal",comparator="≥"} or nil)
        end
        link.arm.inserter_filter_mode="whitelist"
        link.arm.use_filters=true
        link.lab_research=record.research
      end
    end
  end
  d.group_counts[id]=groups
end
local function sync_arm(d,m)
  if m.type=="rocket-silo" then
    -- Rocket parts advance the silo's build progress. There is no product to unload.
    if d.entity.name==station.left then sync_direction(d,m,m.unit_number,d.entity,m) end
    return
  end
  if m.type=="lab" then
    if d.entity.name==station.left then sync_lab(d,m) end
    return
  end
  local box,id=d.entity,m.unit_number
  if box.name==station.right then
    if not next(d.filters) then
      if d.links[id] then unlink_arm(d,id,d.links[id]) end
      return
    end
    sync_direction(d,m,id,m,box)
    return
  end
  if m.type~="asteroid-collector" then sync_direction(d,m,id,box,m) end
  -- One dispatch module per center, with exactly as many filters as one arm.
  local h=storage.centers[d.center]
  local link=d.links[-id]
  if link and link.rule~=h.rule then unlink_arm(d,-id,link) end
  sync_direction(d,m,-id,m,box)
  link=d.links[-id]
  if link and link.rule~=h.rule then
    for slot=1,filter_count do
      local name=h.claim_list[slot]
      link.arm.set_filter(slot,name and {name=name,quality="normal",comparator="≥"} or nil)
    end
    link.arm.inserter_filter_mode="blacklist"
    link.arm.use_filters=#h.claim_list>0
    link.rule=h.rule
  end
end
local function watch(e)
  local reg=script.register_on_object_destroyed(e)
  storage.freight_watches[reg]=e.unit_number
end
local function inside(h,e)
  local a,b=h.entity,e.position
  if not a.valid or a.surface~=e.surface or a.force~=e.force then return false end
  return b.x>=a.position.x-16 and b.x<a.position.x+16 and b.y>=a.position.y-16 and b.y<a.position.y+16
end
local function overlaps(a,b)
  return a.valid and a.surface==b.surface and math.abs(a.position.x-b.position.x)<32
    and math.abs(a.position.y-b.position.y)<32
end
local function owner(e)
  for _,h in pairs(storage.centers) do if inside(h,e) then return h end end
end
local function attach(d,m)
  local box=d.entity
  local id=m.unit_number
  if d.members[id] then return end
  if m.type=="lab" then
    if box.name~=station.left then return end
    d.labs=d.labs or {}
    d.labs[id]=m
  end
  local owners=storage.machine_depots[id]
  if not owners then
    owners={}
    storage.machine_depots[id]=owners
    watch(m)
  end
  owners[box.unit_number]=true
  d.members[id]=m
  d.auto_refresh=nil
  if d.recipe_members then stock.observe(d,m) end
  sync_arm(d,m)
end
local function detach(d,box_id,id,buffer)
  if d.links[id] then unlink_arm(d,id,d.links[id],buffer) end
  if d.group_counts then
    for i=2,(d.group_counts[id] or 0) do
      local key=id.."/"..i
      if d.links[key] then unlink_arm(d,key,d.links[key],buffer) end
    end
    d.group_counts[id]=nil
  end
  if d.links[-id] then unlink_arm(d,-id,d.links[-id],buffer) end
  if d.recipe_members then stock.remove(d,id) end
  if d.labs then d.labs[id]=nil end
  d.members[id]=nil
  d.auto_refresh=nil
  local owners=storage.machine_depots[id]
  if owners then
    owners[box_id]=nil
    if not next(owners) then storage.machine_depots[id]=nil end
  end
end
local function detach_machine(id)
  for box_id in pairs(storage.machine_depots[id] or {}) do
    local d=storage.depots[box_id]
    detach(d,box_id,id)
    if d.recipe_members and d.entity.valid then stock.assign(d) end
  end
end
local function init_box(e)
  local id=e.unit_number
  local d=storage.depots[id] or {entity=e}
  storage.depots[id]=d
  if d.members then return d end
  d.members={};d.links=d.links or {}
  d.arm_name=desired_arm(e)
  if e.name==station.right then
    d.filters=d.filters or {d.filter};d.filter=nil
    for slot,name in pairs(d.filters) do if not prototypes.item[name] then d.filters[slot]=nil end end
    dispatch.assign(d)
  else stock.reset(d) end
  watch(e)
  return d
end
local function release_box(d,buffer)
  if d.auto_enabled then auto.clear(d) end
  for id in pairs(d.members) do detach(d,d.entity.unit_number,id,buffer) end
  d.center=nil
  local inv=d.entity.get_inventory(defines.inventory.chest)
  if d.slot_names then
    for i=1,#inv do inv.set_filter(i,nil) end
    d.slot_names=nil;d.manual_slots=nil;d.missing_items=nil
  end
  d.entity.custom_status={diode=defines.entity_status_diode.yellow,label={"district-freight.outside"}}
end
local function rules(h)
  local right=h[station.right]
  local d=right and right.valid and h.boxes[right.unit_number] and storage.depots[right.unit_number]
  local names={}
  if d then
    for slot=1,filter_count do
      local name=d.filters[slot]
      if name and not (d.shared_slots and d.shared_slots[slot]) then names[#names+1]=name end
    end
  end
  table.sort(names)
  h.claim_list=names
  h.rule="blacklist:"..table.concat(names,",")
end
local function refresh(h,skip)
  local e=h.entity
  local machines,boxes={},{}
  local rect=area(e)
  for _,m in ipairs(e.surface.find_entities_filtered{area=rect,force=e.force,type=machine_types}) do
    if m.unit_number~=skip and inside(h,m) then machines[m.unit_number]=m end
  end
  for _,name in ipairs(depots) do
    local box=h[name]
    if box and box.valid and box.unit_number~=skip and inside(h,box) then
      local d=init_box(box)
      if d.center~=e.unit_number then box.custom_status=nil;d.stock_dirty=true end
      d.center=e.unit_number
      boxes[box.unit_number]=true
    end
  end
  for id in pairs(h.boxes) do
    local d=storage.depots[id]
    if not boxes[id] and d and d.entity.valid and d.center==e.unit_number then release_box(d) end
  end
  h.boxes=boxes
  rules(h)
  for id in pairs(boxes) do
    local d=storage.depots[id]
    for mid in pairs(d.members) do if not machines[mid] then detach(d,id,mid) end end
    for mid,m in pairs(machines) do
      if not d.members[mid] then attach(d,m)
      else
        if d.recipe_members then stock.observe(d,m) end
        sync_arm(d,m)
      end
    end
    if d.auto_enabled then auto.refresh(d) end
    if d.recipe_members then stock.assign(d) end
    if d.retry_dispatch_slots then dispatch.assign(d) end
  end
  h.next_scan=game.tick+math.random(270,330)
end
-- Both warehouse entities stay alive through the native fast-replace operation.
local function rebind_center(h,previous_id,e)
  storage.centers[previous_id]=nil
  h.replacing=nil;h.entity=e
  storage.centers[e.unit_number]=h
  station.mount(h)
  for id in pairs(h.boxes) do storage.depots[id].center=e.unit_number end
  watch(e);center_view.install(h)
end
local function add_center(e,event)
  local id=e.unit_number
  if storage.centers[id] then return end
  for previous_id,h in pairs(storage.centers) do
    local r=h.replacing
    if r and r.target==e.name and r.surface==e.surface_index and r.force==e.force_index
      and r.x==e.position.x and r.y==e.position.y then
      rebind_center(h,previous_id,e)
      return
    end
    local a=h.entity
    if overlaps(a,e) then
      local p=event and event.player_index and game.get_player(event.player_index)
      if p then p.create_local_flying_text{text={"district-freight.overlap"},position=e.position} end
      local robot=event and event.robot
      local inventory=p and p.get_main_inventory() or (robot and robot.get_inventory(defines.inventory.robot_cargo))
      local platform=event and event.platform
      if platform and platform.hub then inventory=platform.hub.get_inventory(defines.inventory.hub_main) end
      local consumed=event and event.consumed_items
      local item=e.name==station.advanced and station.advanced or "district-center"
      if robot or platform or (consumed and consumed.get_item_count{name=item,quality=e.quality.name}>0) then
        local stack={name=item,count=1,quality=e.quality.name}
        if not inventory or inventory.insert(stack)==0 then e.surface.spill_item_stack{position=e.position,stack=stack,force=e.force} end
      end
      e.destroy()
      return
    end
  end
  local h={entity=e,boxes={}}
  storage.centers[id]=h;station.mount(h);center_view.install(h);watch(e);refresh(h)
  local tags=event and event.tags
  if h[station.left] then orders.restore(storage.depots[h[station.left].unit_number],tags) end
  if h[station.right] and tags and tags.district_dispatch then
    local d=storage.depots[h[station.right].unit_number]
    for i=1,filter_count do local v=tags.district_dispatch[tostring(i)];if v and prototypes.item[v] then d.filters[i]=v end end
    local shared=tags.district_dispatch_shared
    if type(shared)=="table" then
      d.shared_slots={}
      for i=1,filter_count do
        if shared[tostring(i)]==true then d.shared_slots[i]=true end
      end
    end
    d.stack_limits={}
    local limits=tags.district_dispatch_limits or {}
    for i=1,filter_count do d.stack_limits[i]=dispatch.parse(limits[tostring(i)]) end
    update_dispatch(d)
    refresh(h)
  end
end
-- Replace the shell while keeping both warehouse entities and their inventories live.
function orders.upgrade_center(player,d)
  local h=storage.centers[d.center]
  if not (h and h.entity.valid and h.entity.name==station.name) then return end
  local old=h.entity
  if player.force~=old.force or not old.force.technologies[station.advanced].researched then return end
  local platform=old.surface.platform
  local inv
  if platform and platform.hub then inv=platform.hub.get_inventory(defines.inventory.hub_main)
  elseif player.can_reach_entity(d.entity) then inv=player.get_main_inventory() end
  local cost={name="roboport",quality=old.quality.name,count=1}
  if not inv or inv.get_item_count(cost)==0 then
    player.print({"district-freight.port-required",old.quality.localised_name});return
  end
  local e=old.surface.create_entity{name=station.advanced,position=old.position,force=old.force,quality=old.quality}
  if not e then return end
  inv.remove(cost)
  rebind_center(h,old.unit_number,e)
  old.destroy()
  orders.show(player,d)
end
local function register(e,event)
  if not (e and e.valid and e.unit_number) then return end
  if e.name==orders.request_box then
    local id=e.unit_number
    local d=storage.air_requesters[id] or {entity=e}
    storage.air_requesters[id]=d
    stock.reset(d)
    if event and event.tags and event.tags.district_air_orders then orders.restore(d,event.tags)
    else stock.assign(d,true) end
    watch(e)
    return
  end
  if e.name==air.supply_box then
    storage.air_suppliers[e.unit_number]=e
    watch(e)
    return
  end
  if e.name==air.name or e.name==air.large then air.add(e);return end
  if e.type=="entity-ghost" and station.is_center(e.ghost_name) then
    for _,h in pairs(storage.centers) do
      local c=h.entity
      if overlaps(c,e) then
        if c.force==e.force and c.name==station.name and e.ghost_name==station.advanced
          and c.position.x==e.position.x and c.position.y==e.position.y then return end
        e.destroy();return
      end
    end
  end
  if station.is_center(e.name) then add_center(e,event);return end
  if not colors[e.name] and not is_machine(e) then return end
  local h=owner(e)
  if colors[e.name] then
    if h and (e==h[e.name]) then refresh(h) else release_box(init_box(e)) end
  elseif h then
    for id in pairs(h.boxes) do
      local d=storage.depots[id]
      attach(d,e)
      if d.recipe_members then stock.assign(d) end
    end
  end
end
local function robot_center_research(force)
  local tech=force.technologies[station.advanced]
  local port=force.recipes.roboport
  if tech then tech.enabled=tech.researched or (port and port.enabled) or false end
end
script.on_event(defines.events.on_force_created,function(ev) robot_center_research(ev.force) end)
local function rebuild_registry()
  for _,f in pairs(game.forces) do robot_center_research(f) end
  air.rebuild()
  for _,h in pairs(storage.centers or {}) do center_view.remove(h) end
  storage.machine_depots={};storage.freight_watches={};storage.centers={}
  for id,d in pairs(storage.depots) do
    if d.auto_enabled then auto.clear(d) end
    for _,hand in pairs(d.idle or {}) do
      if hand.sprite and hand.sprite.valid then hand.sprite.destroy() end
      if hand.cargo and hand.cargo.valid then hand.cargo.destroy() end
    end
    d.idle=nil;d.machines=nil;d.cursor=nil
    if d.entity.valid then
      for key,link in pairs(d.links or {}) do unlink_arm(d,key,link) end
      d.members=nil;d.center=nil;d.group_counts=nil;d.labs=nil
    else
      -- Removed standalone depots leave separate native inserter entities behind.
      for _,link in pairs(d.links or {}) do
        if link.arm and link.arm.valid then link.arm.destroy() end
        if link.silo_input and link.silo_input.valid then link.silo_input.destroy() end
      end
      storage.depots[id]=nil
    end
  end
  local previous_requests=storage.air_requesters or {}
  storage.air_requesters={}
  storage.air_suppliers={}
  for _,surface in pairs(game.surfaces) do
    for _,box in ipairs(surface.find_entities_filtered{name=orders.request_box}) do
      storage.air_requesters[box.unit_number]=previous_requests[box.unit_number]
      register(box)
    end
    for _,box in ipairs(surface.find_entities_filtered{name=air.supply_box}) do register(box) end
    for _,e in ipairs(surface.find_entities_filtered{name={station.name,station.advanced}}) do add_center(e) end
    for _,e in ipairs(surface.find_entities_filtered{name=depots}) do
      local h=owner(e)
      if not h or e~=h[e.name] then release_box(init_box(e)) end
    end
  end
end
local function queue_lab_update(ev)
  local force=ev.force or ev.research.force
  storage.pending_lab_forces=storage.pending_lab_forces or {}
  storage.pending_lab_forces[force.index]=true
end
-- Read current_research after the engine finishes the queue transition.
local function update_labs()
  local pending=storage.pending_lab_forces
  storage.pending_lab_forces=nil
  for _,d in pairs(storage.depots) do
    if d.labs and d.entity.valid and pending[d.entity.force.index] then
      for _,lab in pairs(d.labs) do
        if lab.valid then stock.observe(d,lab);sync_lab(d,lab) end
      end
      if d.auto_enabled then auto.refresh(d) end
      stock.assign(d)
    end
  end
end
script.on_event({defines.events.on_research_started,defines.events.on_research_queued,
  defines.events.on_research_cancelled,defines.events.on_research_moved},queue_lab_update)
local function refresh_technology(ev)
  queue_lab_update(ev)
  local force=ev.force or ev.research.force
  robot_center_research(force)
  if ev.research and not research_for_arm[ev.research.name] then return end
  for _,d in pairs(storage.depots) do
    if d.entity.valid and d.entity.force==force then
      d.arm_name=desired_arm(d.entity)
      for _,m in pairs(d.members) do if m.valid then sync_arm(d,m) end end
    end
  end
end
script.on_event({defines.events.on_research_finished,defines.events.on_research_reversed,defines.events.on_technology_effects_reset},refresh_technology)
script.on_event(defines.events.on_forces_merged,rebuild_registry)
script.on_configuration_changed(function()
  -- Legacy Lua migrations finish before this event, including airport ID remapping.
  if storage.import_legacy then
    local legacy=remote.call("interlink-legacy","take")
    for key,value in pairs(legacy) do storage[key]=value end
    storage.import_legacy=nil
  end
  rebuild_registry()
  for _,r in pairs(storage.routes) do
    if not r.pipe and r.a.valid and r.b.valid then
      local a,b=r.a.position,r.b.position
      local length=endpoints.length(a.x-b.x,a.y-b.y)
      local delay=endpoints.delay(length,r.rate/4)
      r.distance=math.ceil(length)
      show_belt_length(r)
      if delay~=r.delay then
        for _,lane in ipairs(r.lanes) do
          for slot,due in pairs(lane.times) do
            lane.times[slot]=due+(delay-r.delay)
          end
        end
        r.delay=delay
      end
    end
  end
  for _,p in pairs(game.players) do
    views.toggle(p,p.is_shortcut_toggled("district-show-routes"))
    views.preview(p)
  end
end)

script.on_init(function()
  if remote.interfaces["interlink-legacy"] and remote.call("interlink-legacy","has_data") then
    storage.import_legacy=true
    return
  end
  storage.depots={}; storage.routes={}; storage.by_end={}; storage.pending={}; storage.drawings={}
  rebuild_registry()
end)
script.on_event(defines.events.on_entity_cloned,function(ev)
  local e=ev.destination
  if arm_by_name[e.name] or e.name==auto.counter or e.name=="district-silo-input" then e.destroy();return end
  local source=e.name==orders.request_box and orders.depot(ev.source)
  register(e,source and {tags=orders.tags(source)} or nil)
end)

-- Only saves from before native inserters can still have animated cargo in transit.
local function deposit(stack,inv)
  if not (inv and inv.valid) then return end
  local n=inv.insert(stack)
  if n==stack.count then stack.clear()
  elseif n>0 then stack.count=stack.count-n end
end

local function return_cargo(h,stack)
  if h.from.valid then
    local inv
    if h.feeding then inv=h.from.get_inventory(defines.inventory.chest)
    else inv=h.from.get_output_inventory() end
    deposit(stack,inv)
  end
  if stack.valid_for_read and h.surface.valid then
    h.surface.spill_item_stack{position={h.x,h.y+0.4},stack=stack,enable_looted=true,
      allow_belts=false,use_start_position_on_failure=true}
  end
end

local function advance_hand(h,tick)
  local stack=h.cargo[1]
  if not stack.valid_for_read then return true end
  if not h.to.valid or not h.dst.valid or h.to.surface~=h.surface or
     (h.from.valid and h.from.force~=h.to.force) or stack.name~=h.name then
    return_cargo(h,stack)
    return true
  end
  if h.feeding then
    if not h.from.valid then return_cargo(h,stack);return true end
    if h.recipe then
      local recipe,quality=h.to.get_recipe()
      if not recipe or recipe.name~=h.recipe or (quality and quality.name~=stack.quality.name) then
        return_cargo(h,stack);return true
      end
    end
  end
  local elapsed=tick-h.start
  if h.duration>1 and elapsed<=h.duration and h.sprite.valid then
    local u=elapsed/h.duration
    h.sprite.target={h.x+h.dx*u,h.y+h.dy*u-4*h.height*u*(1-u)}
  end
  if elapsed>=h.duration and (elapsed-h.duration)%6==0 then deposit(stack,h.dst) end
  if not stack.valid_for_read then return true end
  if elapsed>=h.duration and not h.at_target and h.sprite.valid then
    h.sprite.target={h.x+h.dx,h.y+h.dy}
    h.at_target=true
  end
  return false
end

local function finish_legacy_hands(tick)
  for id,h in pairs(storage.hands) do
    if advance_hand(h,tick) then
      if h.sprite.valid then h.sprite.destroy() end
      h.cargo.destroy()
      storage.hands[id]=nil
    end
  end
  if not next(storage.hands) then storage.hands=nil end
end
local function belt_inventory(player)
  if player.controller_type==defines.controllers.remote and player.character then
    return player.character.get_main_inventory()
  end
  return player.get_main_inventory()
end
local function connect(a,b,payer)
  if not (a and a.valid and b and b.valid and a~=b and is_endpoint(a) and is_endpoint(b)) then return false,"请选择入口，再选择出口。" end
  if a.surface~=b.surface or a.force~=b.force or a.name~=b.name then return false,"两端必须同地表、同阵营、同等级。" end
  if storage.by_end[a.unit_number] or storage.by_end[b.unit_number] then return false,"端点已连接。拆除一端可解除连接。" end
  local dx,dy=a.position.x-b.position.x,a.position.y-b.position.y
  local pipe=a.name==endpoints.pipe
  local length=pipe and (math.abs(dx)+math.abs(dy)) or endpoints.length(dx,dy)
  local distance=math.ceil(length)
  if not endpoints.in_range(a.name,a.position.x-b.position.x,a.position.y-b.position.y) then
    return false,pipe and "管口横向、纵向距离各不能超过 65536 格。" or "地下带最大距离为 512 格。"
  end
  local material=pipe and "pipe" or belts[tier(a)]
  local inventory=belt_inventory(payer)
  if not inventory or inventory.get_item_count{name=material,quality="normal"}<distance then
    return false,{"district-freight.missing-material",prototypes.item[material].localised_name,distance},true
  end
  local r={a=a,b=b,owner=payer.index,a_id=a.unit_number,b_id=b.unit_number,surface=a.surface,origin=a.position,distance=distance,material=material}
  if pipe then
    local fa=a.get_fluid_segment_fluid(1) or a.get_fluid_segment_filter(1)
    local fb=b.get_fluid_segment_fluid(1) or b.get_fluid_segment_filter(1)
    if fa and fb and fa.name~=fb.name then return false,{"district-freight.fluid-conflict"} end
    a.add_fluid_box_linked_connection(1,b,1)
    if a.get_fluid_box_linked_connection(1)~=b then return false,{"district-freight.pipe-failed"} end
    r.pipe=true
  else
    local speed=prototypes.entity[material].belt_speed
    r.delay=endpoints.delay(length,speed)
    r.credit=0
    r.rate=speed*4
    r.lanes={}
    for i=1,2 do r.lanes[i]={inv=game.create_inventory(distance*4),times={},first=1,last=1,n=0} end
    set_end_type(a,"input")
    set_end_type(b,"output")
    show_belt_length(r)
  end
  inventory.remove{name=material,count=distance,quality="normal"}
  storage.routes[a.unit_number]=r
  storage.by_end[a.unit_number]=a.unit_number;storage.by_end[b.unit_number]=a.unit_number
  views.add(a.unit_number)
  if pipe then return true,{"district-freight.pipe-connected",distance} end
  return true,("已连接 %d 格，运输时间 %.1f 秒。"):format(distance,r.delay/60)
end
for _,event in ipairs({defines.events.on_built_entity,defines.events.on_robot_built_entity,
  defines.events.script_raised_built,defines.events.script_raised_revive,defines.events.on_space_platform_built_entity}) do
  script.on_event(event,function(ev)
    local e=ev.entity
    if upgrades.finish(ev,views,endpoints,show_belt_length) then return end
    register(e,ev)
    if not e.valid then return end
    if rebuild.built(ev) then return end
    if ev.name~=defines.events.on_built_entity or not is_endpoint(e) then return end
    local p=game.get_player(ev.player_index)
    local consumed=ev.consumed_items
    local direct=consumed and consumed.get_item_count(e.name)>0
    if not direct and not rebuild.hand_placed(p,e) then return end
    local a=storage.pending[p.index]
    if not a or not a.valid or a.surface~=e.surface or a.name~=e.name or
       a.force~=p.force or storage.by_end[a.unit_number] then
      storage.pending[p.index]=e
      views.preview(p)
      return
    end
    if a==e then return end
    local ok,msg=connect(a,e,p)
    if ok then placement.stop(p.index);storage.pending[p.index]=nil;views.hover(p,a.unit_number) else p.print(msg) end
  end)
end
local function spill(e,stack)
  e.surface.spill_item_stack{position=e.position,stack=stack,enable_looted=true,allow_belts=false}
end
local function disconnect(rid,e,player)
  upgrades.cancel(rid)
  views.remove(rid)
  local r=storage.routes[rid]
  local inventory=player and belt_inventory(player)
  if not r.pipe then
    if r.a.valid then r.a.custom_status=nil end
    if r.b.valid then r.b.custom_status=nil end
  end
  if r.pipe then
    local port=r.a.valid and r.a or r.b
    if port.valid and port.get_fluid_box_linked_connection(1) then port.remove_fluid_box_linked_connection(1) end
  end
  for _,q in ipairs(r.lanes or {}) do
    for i=1,#q.inv do
      local stack=q.inv[i]
      if stack.valid_for_read then
        local received=inventory and inventory.insert(stack) or 0
        if received<stack.count then
          stack.count=stack.count-received
          if e then spill(e,stack) end
        end
      end
    end
    q.inv.destroy()
  end
  if e then
    local belt=r.material or r.belt or belts[tier(e)]
    local returned=inventory and inventory.insert{name=belt,count=r.distance} or 0
    if returned<r.distance then spill(e,{name=belt,count=r.distance-returned}) end
  end
  storage.by_end[r.a_id or r.a.unit_number]=nil
  storage.by_end[r.b_id or r.b.unit_number]=nil
  storage.routes[rid]=nil
end

local function click_endpoint(ev)
  if ev.in_gui then return end
  local p=game.get_player(ev.player_index)
  local e=p.selected
  if not e or e.force~=p.force or not is_endpoint(e) then return end
  local a=storage.pending[p.index]
  if a and not a.valid then placement.stop(p.index);storage.pending[p.index]=nil;a=nil end
  local rid=storage.by_end[e.unit_number]
  local ctrl=ev.input_name=="district-select-intake"
  if ctrl and rid and storage.routes[rid].a==e then
    if upgrades.cancel(rid,show_belt_length) then return end
    rebuild.forget(storage.routes[rid])
    disconnect(rid,e,p)
    storage.pending[p.index]=e
    views.preview(p)
    return
  end
  if ctrl and not a and not rid then
    storage.pending[p.index]=e
    views.preview(p)
    return
  end
  if not a or a==e then return end
  local ok,msg=connect(a,e,p)
  if ok then
    placement.stop(p.index);storage.pending[p.index]=nil
    views.hover(p,a.unit_number)
  end
  p.print(msg)
end
local function cancel_pairing(ev)
  if storage.pending[ev.player_index] then
    placement.stop(ev.player_index);storage.pending[ev.player_index]=nil
    views.clear_hover(ev.player_index)
  end
end
script.on_event(defines.events.on_player_cursor_stack_changed,function(ev)
  center_view.update(game.get_player(ev.player_index))
  local a=storage.pending[ev.player_index]
  if not a or not a.valid then return end
  local p=game.get_player(ev.player_index)
  local stack=p.cursor_stack
  if stack and stack.valid_for_read and stack.name~=a.name then
    cancel_pairing(ev)
  elseif stack and stack.valid_for_read and stack.name==a.name then
    views.preview(p)
  elseif (storage.freight_placement_cells or {})[p.index] then
    cancel_pairing(ev)
  end
end)
script.on_event(defines.events.on_player_left_game,function(ev) cancel_pairing(ev);center_view.update(game.get_player(ev.player_index)) end)
script.on_event("district-cancel-pairing",cancel_pairing)
script.on_event(defines.events.on_player_changed_surface,function(ev) cancel_pairing(ev);center_view.update(game.get_player(ev.player_index)) end)
script.on_event("district-select-intake",click_endpoint)
script.on_event("district-confirm-outlet",click_endpoint)
script.on_event(defines.events.on_player_removed,function(ev)
  views.reset(ev.player_index)
  placement.stop(ev.player_index);storage.pending[ev.player_index]=nil
end)
local function advance(r,tick)
  r.credit=r.credit+r.rate
  if r.credit<1 then return end
  r.credit=r.credit-1
  for i,q in ipairs(r.lanes) do
    local cap=#q.inv
    if q.n>0 and q.times[q.first]<=tick then
      local stack=q.inv[q.first]
      local out=r.b.get_transport_line(i)
      if not stack.valid_for_read or out.insert_at_back(stack,stack.count) then
        stack.clear();q.times[q.first]=nil;q.first=q.first%cap+1;q.n=q.n-1
      end
    end
    if q.n<cap then
      local line=r.a.get_transport_line(i)
      if #line>0 then
        local stack=line[1]
        local slot=q.inv[q.last]
        if slot.transfer_stack(stack) then
          q.times[q.last]=tick+r.delay;q.last=q.last%cap+1;q.n=q.n+1
        end
      end
    end
  end
end
local function remove_registration(id,buffer)
  if storage.air_requesters[id] then storage.air_requesters[id]=nil;return end
  if storage.air_suppliers and storage.air_suppliers[id] then
    storage.air_suppliers[id]=nil
    return
  end
  local h=storage.centers[id]
  if h then
    center_view.remove(h)
    storage.centers[id]=nil
    for bid in pairs(h.boxes) do
      local d=storage.depots[bid]
      if d and d.entity.valid then release_box(d,buffer) end
    end
    station.unmount(h,buffer)
    return
  end
  local d=storage.depots[id]
  if d then
    if d.auto_enabled then auto.clear(d) end
    for key in pairs(d.members or {}) do detach(d,id,key) end
    local center=d.center and storage.centers[d.center]
    storage.depots[id]=nil
    if center and center.entity.valid then center.boxes[id]=nil;refresh(center,id) end
  else
    detach_machine(id)
  end
end
script.on_event(defines.events.on_object_destroyed,function(ev)
  local id=storage.freight_watches[ev.registration_number]
  if id then
    storage.freight_watches[ev.registration_number]=nil
    remove_registration(id)
  end
end)
script.on_event(defines.events.script_raised_teleported,function(ev)
  local e=ev.entity
  if station.is_center(e.name) then
    local previous=ev.old_position
    for id,h in pairs(storage.centers) do
      local a=h.entity
      if id~=e.unit_number and overlaps(a,e) then
        e.teleport(previous,ev.old_surface_index);return
      end
    end
    local center=storage.centers[e.unit_number]
    local left=center[station.left]
    local depot=left and left.valid and storage.depots[left.unit_number]
    if depot and depot.auto_enabled then auto.clear(depot) end
    station.move(center)
    center_view.install(storage.centers[e.unit_number])
    refresh(storage.centers[e.unit_number])
  elseif colors[e.name] then
    local d=storage.depots[e.unit_number]
    local h=d and d.center and storage.centers[d.center]
    if h then refresh(h,e.unit_number) end
    register(e)
  elseif is_machine(e) then detach_machine(e.unit_number);register(e) end
end)
local function unregister(e,player)
  if not e or not e.valid or not e.unit_number then return end
  local id=e.unit_number
  if is_endpoint(e) then
    for index,a in pairs(storage.pending) do
      if not a.valid or a==e then
        placement.stop(index);storage.pending[index]=nil
        views.clear_hover(index)
      end
    end
  end
  remove_registration(id)
  local rid=storage.by_end[id]
  if not rid then return end
  if player and storage.routes[rid].a.valid and storage.routes[rid].b.valid then rebuild.remember(storage.routes[rid],player) end
  disconnect(rid,e,player)
end
for _,event in ipairs({defines.events.on_pre_player_mined_item,defines.events.on_robot_pre_mined,
  defines.events.on_entity_died,defines.events.script_raised_destroy}) do
  script.on_event(event,function(ev)
    if ev.name==defines.events.on_pre_player_mined_item and is_endpoint(ev.entity) then return end
    if (station.is_center(ev.entity.name) or ev.entity.name==station.left or ev.entity.name==station.right)
      and (ev.name==defines.events.on_pre_player_mined_item or ev.name==defines.events.on_robot_pre_mined) then return end
    local actor
    if is_endpoint(ev.entity) then
      actor=rebuild.actor(ev.entity)
      if not actor and ev.name==defines.events.on_robot_pre_mined then
        local r=storage.routes[storage.by_end[ev.entity.unit_number]]
        actor=(r and r.owner and game.get_player(r.owner)) or ev.entity.last_user
        if actor and actor.force~=ev.entity.force then actor=nil end
      end
      if ev.name==defines.events.on_entity_died then actor=nil end
    end
    unregister(ev.entity,actor)
  end)
end
local function mine_station(ev)
  local e=ev.entity
  local parent=(storage.station_parts or {})[e.unit_number]
  local h=storage.centers[parent or e.unit_number]
  if not h or not station.is_center(h.entity.name) then return end
  if not parent then
    local target=station.replacement_target(ev)
    if target then
      h.replacing={target=target,surface=e.surface_index,force=e.force_index,x=e.position.x,y=e.position.y}
      return true
    end
  end
  if parent and h.entity.name==station.advanced then
    local q=h.entity.quality.name
    ev.buffer.remove{name="district-center",quality=e.quality.name,count=1}
    ev.buffer.insert{name=station.advanced,quality=q,count=1}
    for _,i in ipairs({defines.inventory.roboport_robot,defines.inventory.roboport_material}) do
      local inv=h.entity.get_inventory(i)
      for slot=1,#inv do
        if inv[slot].valid_for_read then ev.buffer.insert(inv[slot]);inv[slot].clear() end
      end
    end
  end
  h.mined_part=e
  remove_registration(h.entity.unit_number,ev.buffer)
  if parent and h.entity.valid then h.entity.destroy() end
  return true
end
script.on_event(defines.events.on_space_platform_mined_entity,function(ev)
  if not mine_station(ev) then
    local e=ev.entity
    unregister(e,is_endpoint(e) and rebuild.actor(e) or nil)
  end
end)
script.on_event(defines.events.on_robot_mined_entity,mine_station)
script.on_event(defines.events.on_player_mined_entity,function(ev)
  if mine_station(ev) then return end
  if upgrades.mined(ev) then return end
  if is_endpoint(ev.entity) then unregister(ev.entity,game.get_player(ev.player_index)) end
end)
script.on_event(defines.events.on_pre_surface_deleted,function(ev)
  for _,r in pairs(storage.routes) do if r.a.surface.index==ev.surface_index then unregister(r.a) end end
end)
script.on_event(defines.events.on_tick,function(ev)
  if ev.tick%300==0 then
    for _,d in pairs(storage.air_requesters) do
      if d.stock_dirty and d.entity.valid then stock.assign(d) end
    end
  end
  if ev.tick%5==0 then air.tick(ev.tick) end
  if storage.pending_lab_forces then update_labs() end
  if ev.tick%15==0 and storage.freight_upgrades then upgrades.work(views,endpoints,show_belt_length) end
  if ev.tick%30==0 then rebuild.retry(connect);placement.refresh_pipe_views() end
  if storage.hands then finish_legacy_hands(ev.tick) end
  for id,r in pairs(storage.routes) do
    if r.a.valid and r.b.valid then
      if not r.pipe then advance(r,ev.tick) end
    else
      local other=r.a.valid and r.a or r.b
      if other.valid then disconnect(id,other)
      elseif r.surface and r.surface.valid then disconnect(id,{surface=r.surface,position=r.origin})
      else
        disconnect(id,nil)
      end
    end
  end
  for _,h in pairs(storage.centers) do
    if h.entity.valid and ev.tick>=h.next_scan then refresh(h) end
  end
end)
script.on_event(defines.events.on_selected_entity_changed,function(ev)
  local p=game.get_player(ev.player_index);local old=storage.drawings[p.index]
  if old and old.valid then old.destroy() end
  views.clear_hover(p.index)
  local e=p.selected
  if e and is_endpoint(e) and storage.by_end[e.unit_number] then
    views.hover(p,storage.by_end[e.unit_number])
  elseif storage.pending[p.index] and storage.pending[p.index].valid then
    views.preview(p)
  elseif e and colors[e.name] and owner(e) then
    local box=area(owner(e).entity)
    storage.drawings[p.index]=rendering.draw_rectangle{color=colors[e.name],
      width=3,left_top=box[1],right_bottom=box[2],surface=e.surface,players={p}}
  end
end)
local function depot_for_gui(e)
  local id=e.unit_number
  if not storage.depots[id] then register(e) end
  return storage.depots[id]
end
local panel="district_freight_filter"
script.on_event(defines.events.on_gui_opened,function(ev)
  local p=game.get_player(ev.player_index)
  if p.gui.relative[panel] then p.gui.relative[panel].destroy() end
  local e=ev.entity
  orders.close(p)
  if e and e.valid and (e.name==station.left or e.name==orders.request_box) then
    local d=orders.depot(e)
    if not d then register(e);d=orders.depot(e) end
    if d then orders.show(p,d) end
    return
  end
  if e and e.valid and e.name==station.right then
    local d=depot_for_gui(e)
    if not d then return end
    local frame=p.gui.relative.add{type="frame",name=panel,direction="vertical",caption={"district-freight.dispatch-filters"},
      anchor={gui=defines.relative_gui_type.container_gui,position=defines.relative_gui_position.right}}
    local grid=frame.add{type="table",name="filter_grid",column_count=filter_count+1}
    grid.add{type="label",caption={"district-freight.filter-item"}}
    for i=1,filter_count do
      local btn=grid.add{type="choose-elem-button",name="filter_"..i,elem_type="item",
        tags={district_filter_slot=i}}
      btn.elem_value=d.filters[i]
    end
    grid.add{type="label",caption={"district-freight.stack-limit-label"}}
    for i=1,filter_count do
      local field=grid.add{type="textfield",name="limit_"..i,text=tostring(dispatch.limit(d,i)),
        numeric=true,allow_decimal=false,allow_negative=false,
        tooltip={"district-freight.stack-limit-tip"},tags={district_stack_limit=i}}
      field.style.width=40
    end
    grid.add{type="label",caption={"district-freight.exclusive"}}
    for i=1,filter_count do
      grid.add{type="checkbox",name="exclusive_"..i,
        state=not (d.shared_slots and d.shared_slots[i]),
        tooltip={"district-freight.exclusive-tip"},tags={district_exclusive_slot=i}}
    end
  end
end)
local function dispatch_editor(ev)
  local p=game.get_player(ev.player_index)
  local e=p.opened
  if e and e.valid and e.object_name=="LuaEntity" and e.name==station.right then
    return depot_for_gui(e),p
  end
end
local function sync_field(p,d,key,property,value)
  for _,viewer in pairs(game.connected_players) do
    local frame=viewer.gui.relative[panel]
    if viewer~=p and viewer.opened==d.entity and frame and frame.filter_grid then
      frame.filter_grid[key][property]=value
    end
  end
end
script.on_event(defines.events.on_gui_elem_changed,function(ev)
  if orders.edit(ev) then return end
  local index=ev.element.tags.district_filter_slot
  if not index then return end
  local d,p=dispatch_editor(ev)
  if not d then return end
  local value=ev.element.elem_value
  for i,name in pairs(d.filters) do
    if i~=index and name==value then
      ev.element.elem_value=d.filters[index]
      return
    end
  end
  d.filters[index]=value
  update_dispatch(d)
  local h=d.center and storage.centers[d.center]
  if h then refresh(h) end
  sync_field(p,d,"filter_"..index,"elem_value",value)
end)
script.on_event(defines.events.on_gui_checked_state_changed,function(ev)
  local field=ev.element
  if orders.toggle_auto(ev) then return end
  local i=field.valid and field.tags.district_exclusive_slot
  if not i then return end
  local d,p=dispatch_editor(ev)
  if not d then return end
  d.shared_slots=d.shared_slots or {}
  d.shared_slots[i]=not field.state or nil
  local h=storage.centers[d.center]
  if h and d.filters[i] then
    rules(h)
    local left=storage.depots[h[station.left].unit_number]
    for _,machine in pairs(left.members) do
      if machine.valid then sync_arm(left,machine) end
    end
  end
  sync_field(p,d,"exclusive_"..i,"state",field.state)
end)
local function edit_limit(ev)
  if orders.edit_quantity(ev) then return end
  local field=ev.element
  if not (field and field.valid) then return end
  local i=field.tags.district_stack_limit
  if not i then return end
  local d,p=dispatch_editor(ev)
  if not d then return end
  local n=dispatch.parse(field.text)
  if not n then
    if ev.name==defines.events.on_gui_confirmed then field.text=tostring(dispatch.limit(d,i)) end
    return
  end
  if tostring(n)~=field.text then field.text=tostring(n) end
  if n==dispatch.limit(d,i) then return end
  d.stack_limits=d.stack_limits or {}
  d.stack_limits[i]=n
  update_dispatch(d)
  sync_field(p,d,"limit_"..i,"text",tostring(n))
end
script.on_event({defines.events.on_gui_text_changed,defines.events.on_gui_confirmed},edit_limit)
local function refresh_slots(e)
  if e and e.valid and e.name==orders.request_box then
    local d=orders.depot(e)
    if d then stock.assign(d,true) end
    return
  end
  if e and e.valid and e.name==station.right then
    local d=storage.depots[e.unit_number]
    if d then dispatch.assign(d) end
    return
  end
  if e and e.valid and e.name==station.left then
    local d=storage.depots[e.unit_number]
    if d and d.center and d.recipe_members then stock.assign(d,true) end
  end
end
script.on_event(defines.events.on_entity_settings_pasted,function(ev)
  if ev.destination.name==orders.request_box and ev.source.name==orders.request_box then
    local source,dest=orders.depot(ev.source),orders.depot(ev.destination)
    if source and dest then orders.restore(dest,orders.tags(source)) end
  end
  refresh_slots(ev.destination)
end)
script.on_event(defines.events.on_gui_closed,function(ev)
  orders.close(game.get_player(ev.player_index))
  refresh_slots(ev.entity)
  local frame=game.get_player(ev.player_index).gui.relative[panel]
  if frame then frame.destroy() end
end)

script.on_event(defines.events.on_player_joined_game,function(ev) center_view.update(game.get_player(ev.player_index)) end)

script.on_event(defines.events.on_marked_for_upgrade,upgrades.marked)
