local M={}
local yellow="district-line-in-1"
local red="district-line-in-2"
local material="fast-transport-belt"
local hand,pending={},{}
local function swap(e,name,q,kind,dir)
  local n=e.surface.create_entity{name=name,position=e.position,force=e.force,quality=q,
    direction=dir,type=kind,fast_replace=true,spill=false,create_build_effect_smoke=false}
  if n then n.linked_belt_type=kind;n.direction=dir end
  return n
end
local function bind(r,id,a,b,changed,views,endpoints,label)
  views.remove(id)
  storage.by_end[r.a_id]=nil;storage.by_end[r.b_id]=nil;storage.routes[id]=nil
  r.a=a;r.b=b;r.a_id=a.unit_number;r.b_id=b.unit_number
  storage.routes[r.a_id]=r;storage.by_end[r.a_id]=r.a_id;storage.by_end[r.b_id]=r.a_id
  if changed then
    local speed=prototypes.entity[material].belt_speed
    local delay=endpoints.delay(endpoints.length(a.position.x-b.position.x,a.position.y-b.position.y),speed)
    for _,lane in ipairs(r.lanes) do
      for i,due in pairs(lane.times) do
        lane.times[i]=game.tick+math.ceil(math.max(0,due-game.tick)*delay/r.delay)
      end
    end
    r.delay=delay;r.rate=4*speed;r.material=material
  end
  label(r);views.add(r.a_id)
end
function M.prebuild(ev)
  local stack=game.get_player(ev.player_index).cursor_stack
  hand[ev.player_index]=nil
  if stack and stack.valid_for_read and (stack.name==red or stack.name==yellow) then
    hand[ev.player_index]={name=stack.name,pos=ev.position,tick=ev.tick}
  end
end
function M.mined(ev)
  local e=ev.entity
  local id=storage.by_end[e.unit_number]
  local h=hand[ev.player_index]
  if not id or not h or h.tick~=ev.tick or (e.name~=yellow and e.name~=red)
    or math.floor(h.pos.x)~=math.floor(e.position.x) or math.floor(h.pos.y)~=math.floor(e.position.y) then return end
  local r=storage.routes[id]
  pending[ev.player_index]={r=r,id=id,input=e==r.a,name=e.name,q=e.quality.name,dir=e.direction,
    pos=e.position,target=h.name,paid=ev.buffer.remove{name=e.name,quality=e.quality.name,count=1}}
  hand[ev.player_index]=nil
  return true
end
local function collect_returns(box)
  local inv=box.get_inventory(defines.inventory.chest)
  local plan={}
  for i=1,#inv do
    local stack=inv[i]
    if stack.valid_for_read then
      plan[#plan+1]={id={name=stack.name,quality=stack.quality.name},items={in_inventory={{inventory=defines.inventory.chest,stack=i-1,count=stack.count}}}}
    end
  end
  return box.surface.create_entity{name="item-request-proxy",position=box.position,force=box.force,target=box,removal_plan=plan}
end
local function reclaim(j)
  if j.proxy and j.proxy.valid then j.proxy.destroy() end
  if not j.box.valid then return end
  if j.box.get_inventory(defines.inventory.chest).is_empty() then j.box.destroy()
  else
    storage.freight_returns=storage.freight_returns or {}
    storage.freight_returns[j.box.unit_number]={box=j.box,proxy=collect_returns(j.box)}
  end
end
function M.cancel(id,label)
  local jobs=storage.freight_upgrades
  local j=jobs and jobs[id]
  if not j then return false end
  jobs[id]=nil;reclaim(j)
  local r=storage.routes[id]
  if label and r and r.a.valid and r.b.valid then label(r) end
  return true
end
function M.finish(ev,views,endpoints,label)
  local e=ev.entity
  local x=ev.player_index and pending[ev.player_index]
  if not x or not e.valid or e.name~=x.target or e.position.x~=x.pos.x or e.position.y~=x.pos.y then return end
  pending[ev.player_index]=nil
  local p=game.get_player(ev.player_index)
  local inv=(p.controller_type==defines.controllers.remote and p.character and p.character.get_main_inventory()) or p.get_main_inventory()
  local cursor=p.cursor_stack
  local r=x.r
  local q=e.quality.name
  local function give(name,quality,count)
    if count==0 then return end
    local st={name=name,quality=quality,count=count}
    st.count=count-(inv and inv.insert(st) or 0)
    if st.count>0 then e.surface.spill_item_stack{position=x.pos,stack=st,force=e.force,allow_belts=false} end
  end
  local allowed=x.input and x.name==yellow and e.name==red
  local port={name=red,quality=q,count=1}
  local belt={name=material,count=r.distance,quality="normal"}
  local in_hand=cursor and cursor.valid_for_read and cursor.name==red and cursor.quality.name==q
  local upgraded,peer_quality
  if allowed and inv and (in_hand or inv.get_item_count(port)>0) and inv.get_item_count(belt)>=r.distance then
    peer_quality=r.b.quality.name
    upgraded=swap(r.b,red,q,"output",r.b.direction)
  end
  if upgraded then
    M.cancel(x.id)
    if in_hand then cursor.count=cursor.count-1 else inv.remove(port) end
    inv.remove(belt)
    give(yellow,x.q,x.paid);give(yellow,peer_quality,1);give(r.material,"normal",r.distance)
    e.linked_belt_type="input";e.direction=x.dir
    bind(r,x.id,e,upgraded,true,views,endpoints,label)
  else
    local refund=e.name
    e=assert(swap(e,x.name,x.q,x.input and "input" or "output",x.dir))
    give(refund,q,1)
    bind(r,x.id,x.input and e or r.a,x.input and r.b or e,false,views,endpoints,label)
    local jobs=storage.freight_upgrades
    if jobs and jobs[x.id] then
      local job=jobs[x.id];jobs[x.id]=nil;jobs[r.a_id]=job;job.pc=nil
    end
    p.create_local_flying_text{position=x.pos,text=allowed and {"district-freight.upgrade-short",r.distance,prototypes.item[material].localised_name} or {"district-freight.upgrade-intake"}}
  end
  views.hover(p,r.a_id)
  return true
end
local function request(box,quality,n)
  local plan={}
  local slot=0
  local function add(name,q,count)
    local positions={}
    while count>0 do
      local amount=math.min(count,prototypes.item[name].stack_size)
      positions[#positions+1]={inventory=defines.inventory.chest,stack=slot,count=amount}
      slot=slot+1;count=count-amount
    end
    plan[#plan+1]={id={name=name,quality=q},items={in_inventory=positions}}
  end
  add(red,quality,2);add(material,"normal",n)
  local proxy=box.surface.create_entity{name="item-request-proxy",position=box.position,force=box.force,target=box,modules=plan}

  return proxy
end
function M.marked(ev)
  local e=ev.entity
  local id=storage.by_end[e.unit_number]
  local r=id and storage.routes[id]
  if not r or r.pipe then return end
  local target=e.get_upgrade_target()
  if not target then return end
  e.cancel_upgrade(e.force)
  if e~=r.a or e.name~=yellow or target.name~=red then return end
  storage.freight_upgrades=storage.freight_upgrades or {}
  if storage.freight_upgrades[id] then return end
  local box=e.surface.create_entity{name="district-upgrade-cache",position=e.position,force=e.force}
  box.destructible=false;box.operable=false;box.rotatable=false
  local q=ev.quality and ev.quality.name or "normal"
  storage.freight_upgrades[id]={box=box,proxy=request(box,q,r.distance),quality=q}
  e.custom_status={diode=defines.entity_status_diode.yellow,label={"district-freight.upgrade-progress",0,0,r.distance}}
end
function M.work(views,endpoints,label)
  for id,job in pairs(storage.freight_returns or {}) do
    if not job.box.valid or job.box.get_inventory(defines.inventory.chest).is_empty() then
      if job.proxy and job.proxy.valid then job.proxy.destroy() end
      if job.box.valid then job.box.destroy() end
      storage.freight_returns[id]=nil
    elseif not job.proxy.valid then job.proxy=collect_returns(job.box) end
  end
  for id,j in pairs(storage.freight_upgrades or {}) do
    local r=storage.routes[id]
    if not r or not r.a.valid or not r.b.valid or not j.box.valid then M.cancel(id,label)
    else
      local inv=j.box.get_inventory(defines.inventory.chest)
      local port={name=red,quality=j.quality,count=2}
      local belt={name=material,quality="normal",count=r.distance}
      local pc,bc=inv.get_item_count(port),inv.get_item_count(belt)
      if pc>=2 and bc>=r.distance then
        local aq,bq=r.a.quality.name,r.b.quality.name
        local ad,bd=r.a.direction,r.b.direction
        local a=swap(r.a,red,j.quality,"input",ad)
        local b=a and swap(r.b,red,j.quality,"output",bd)
        if not b then
          if a then bind(r,id,assert(swap(a,yellow,aq,"input",ad)),r.b,false,views,endpoints,label) end
          M.cancel(id,label)
        else
          inv.remove(port);inv.remove(belt)
          inv.insert{name=yellow,count=1,quality=aq};inv.insert{name=yellow,count=1,quality=bq}
          inv.insert{name=r.material,count=r.distance,quality="normal"}
          bind(r,id,a,b,true,views,endpoints,label)
          M.cancel(id)
        end
      elseif not j.proxy.valid then M.cancel(id,label)
      elseif pc~=j.pc or bc~=j.bc then
        j.pc=pc;j.bc=bc
        r.a.custom_status={diode=defines.entity_status_diode.yellow,label={"district-freight.upgrade-progress",pc,bc,r.distance}}
      end
    end
  end
end
return M
