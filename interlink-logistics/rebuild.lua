local station=require("station-modules")
local upgrades=require("line-upgrade")
local center_blueprint=require("center-blueprint")
local endpoints=require("endpoints")
local air_orders=require("air-orders")
-- Blueprint and reconstruction intents. Only the route API moves items or edits live routes.
local M={}
local tag_name="district_freight_route"

local function state()
  if not storage.freight_rebuild then
    storage.freight_rebuild={history={},marks={},waiting={},placements={}}
  end
  return storage.freight_rebuild
end
local function site(e)
  return {surface=e.surface.index,force=e.force.index,name=e.name,position=e.position,unit=e.unit_number}
end
local function key(s)
  return table.concat({s.surface,s.force,s.name,s.position.x,s.position.y},":")
end
local function real(s)
  local surface=game.get_surface(s.surface)
  local e=surface and surface.find_entity(s.name,s.position)
  if e and e.force.index==s.force then return e end
end
local function endpoint_name(e)
  return e.type=="entity-ghost" and e.ghost_name or e.name
end
local function is_end(e)
  return endpoints.is_name(endpoint_name(e))
end
local function plan(a,b)
  return {a=site(a),b=site(b)}
end
function M.remember(route,player)
  local s=state()
  local h=plan(route.a,route.b)
  h.player=player.index
  s.history[key(h.a)]=h
  s.history[key(h.b)]=h
end
function M.forget(route)
  local s=storage.freight_rebuild
  if not s then return end
  local a,b=key(site(route.a)),key(site(route.b))
  for _,position in ipairs({a,b}) do
    local h=s.history[position]
    if h and key(h.a)==a and key(h.b)==b then s.history[position]=nil end
  end
  s.waiting[a..">"..b]=nil
end
function M.actor(e)
  local s=state()
  local index=s.marks[e.unit_number]
  s.marks[e.unit_number]=nil
  return index and game.get_player(index)
end
script.on_event(defines.events.on_marked_for_deconstruction,function(ev)
  if ev.player_index and is_end(ev.entity) and ev.entity.unit_number then
    state().marks[ev.entity.unit_number]=ev.player_index
  end
end)
script.on_event(defines.events.on_cancelled_deconstruction,function(ev)
  if is_end(ev.entity) and ev.entity.unit_number then state().marks[ev.entity.unit_number]=nil end
end)
local function queue(a,b,player,anchor,source)
  local s=state()
  s.waiting[key(a)..">"..key(b)]={a=a,b=b,player=player,anchor=anchor,source=source}
end
local function blueprint(ev,p)
  if ev.record and ev.record.valid then return ev.record end
  for _,stack in pairs({ev.stack,p.blueprint_to_setup,p.cursor_stack}) do
    if stack and stack.valid_for_read and stack.is_blueprint and stack.is_blueprint_setup() then return stack end
  end
end
local function write_connections(bp,mapping)
  local entries=center_blueprint.prepare(bp)
  local selected={}
  for _,entry in ipairs(entries) do
    local e=mapping[entry.entity_number]
    if (entry.name=="district-duplex" or entry.name=="district-robot-center") and e and e.valid then
      local h=storage.centers[e.unit_number]
      local left=h and h["district-turnover"]
      local depot=left and left.valid and storage.depots[left.unit_number]
      if depot then
        for key,value in pairs(air_orders.tags(depot)) do bp.set_blueprint_entity_tag(entry.entity_number,key,value) end
      end
      local part=h and h["district-dispatch"]
      local d=part and storage.depots[part.unit_number]
      if d then
        local filters={}
        for i,name in pairs(d.filters) do filters[tostring(i)]=name end
        bp.set_blueprint_entity_tag(entry.entity_number,"district_dispatch",filters)
        local shared={}
        for i in pairs(d.shared_slots or {}) do shared[tostring(i)]=true end
        bp.set_blueprint_entity_tag(entry.entity_number,"district_dispatch_shared",shared)
        local limits={}
        for i,n in pairs(d.stack_limits or {}) do limits[tostring(i)]=n end
        bp.set_blueprint_entity_tag(entry.entity_number,"district_dispatch_limits",limits)
      end
    elseif entry.name==air_orders.request_box and e and e.valid and e.name==entry.name then
      local d=air_orders.depot(e)
      if d then
        for key,value in pairs(air_orders.tags(d)) do bp.set_blueprint_entity_tag(entry.entity_number,key,value) end
      end
    end
    if endpoints.is_name(entry.name) and e and e.valid and e.name==entry.name then
      selected[e.unit_number]=true
    end
  end
  for _,entry in ipairs(entries) do
    local n=entry.entity_number
    local e=mapping[n]
    if e and e.valid and e.name==entry.name and selected[e.unit_number] then
      local id=storage.by_end[e.unit_number]
      local r=id and storage.routes[id]
      if r then
        local intake=e==r.a
        local peer=intake and r.b or r.a
        bp.set_blueprint_entity_tag(n,tag_name,{id=id,intake=intake,both=selected[peer.unit_number] or false,
          peer=site(peer),source=site(e)})
      end
    end
  end
end
local final_blueprint,final_tick
function M.capture(ev)
  local p=game.get_player(ev.player_index)
  local bp=blueprint(ev,p)
  if bp and not (final_tick==game.tick and final_blueprint==bp) then
    write_connections(bp,ev.mapping.get())
  end
end
script.on_event(defines.events.on_player_setup_blueprint,M.capture)
-- Modded entities may be spliced out of a mixed blueprint. Use the mapping
-- produced by the blueprint editor after the final entity numbers are assigned.
if prototypes.custom_event["cooperative-blueprinting-v1-on_post_extract"] then
  script.on_event("cooperative-blueprinting-v1-on_post_extract",function(ev)
    write_connections(ev.blueprint,ev.mapping)
    final_blueprint,final_tick=ev.blueprint,game.tick
  end)
end
script.on_event(defines.events.on_pre_build,function(ev)
  upgrades.prebuild(ev)
  local p=game.get_player(ev.player_index)
  station.prebuild(ev,p)
  local cursor=p.cursor_stack
  if not storage.freight_rebuild and not (cursor and cursor.valid_for_read and endpoints.is_name(cursor.name)) then return end
  local s=state()
  s.placements[p.index]=nil
  s.hand=s.hand or {}
  s.hand[p.index]=cursor and cursor.valid_for_read and {tick=game.tick,name=cursor.name,position=ev.position} or nil
end)
function M.hand_placed(p,e)
  local hand=(state().hand or {})[p.index]
  return hand and hand.tick==game.tick and hand.name==e.name and
    math.abs(hand.position.x-e.position.x)<=0.5 and math.abs(hand.position.y-e.position.y)<=0.5
end
local function placed(e)
  local s=site(e)
  s.name=endpoint_name(e)
  return s
end
function M.built(ev)
  local e=ev.entity
  if not is_end(e) then return end
  local s=state()
  local pos=placed(e)
  local tags=ev.tags or (e.type=="entity-ghost" and e.tags)
  local t=tags and tags[tag_name]
  local actor=ev.player_index or (e.last_user and e.last_user.index)
  -- Placement processing already recorded the ghosts at their final world positions.
  if t and t.placed then return true end
  if t and actor then
    if t.both then
      local group=s.placements[actor]
      if not group or group.tick~=game.tick then
        group={tick=game.tick,pairs={}}
        s.placements[actor]=group
      end
      local parts=group.pairs[t.id] or {}
      group.pairs[t.id]=parts
      parts[t.intake and "a" or "b"]=pos
      if parts.a and parts.b then
        queue(parts.a,parts.b,actor)
        group.pairs[t.id]=nil
      end
    elseif t.peer and pos.surface==t.peer.surface and pos.force==t.peer.force then
      local a=t.intake and pos or t.peer
      local b=t.intake and t.peer or pos
      queue(a,b,actor,t.peer,t.source)
    end
    if e.type=="entity-ghost" then
      tags=e.tags
      tags[tag_name]={placed=true}
      e.tags=tags
    end
  elseif not t then
    local h=s.history[key(pos)]
    if h then queue(h.a,h.b,actor or h.player);return true end
  end
  return not not t
end

-- Pasting onto an existing endpoint applies blueprint settings without building it.
script.on_event(defines.events.on_blueprint_settings_pasted,function(ev)
  if ev.tags and ev.tags[tag_name] then M.built(ev) end
end)
local function ghost_at(s)
  local surf=game.get_surface(s.surface)
  return surf and surf.count_entities_filtered{position=s.position,name="entity-ghost",ghost_name=s.name,force=s.force,limit=1}>0
end
function M.retry(connect)
  local s=storage.freight_rebuild
  if not s then return end
  for k,j in pairs(s.waiting) do
    local a,b=real(j.a),real(j.b)
    local p=game.get_player(j.player)
    if not p or p.force.index~=j.a.force or
       (not a and not ghost_at(j.a)) or (not b and not ghost_at(j.b)) then
      s.waiting[k]=nil
    elseif a and b then
      local occupied=storage.by_end[a.unit_number] or storage.by_end[b.unit_number]
      local source=j.source and real(j.source)
      if j.anchor and (real(j.anchor) or {}).unit_number~=j.anchor.unit then
        s.waiting[k]=nil
      elseif source and source.unit_number==j.source.unit and not source.to_be_deconstructed() then
        -- A plain copy leaves its original intact. It must not take that route.
        s.waiting[k]=nil
      elseif occupied then
        local r=storage.routes[occupied]
        -- A cut can be pasted before a robot removes its source.
        if not (r.a.to_be_deconstructed() or r.b.to_be_deconstructed()) then s.waiting[k]=nil end
      elseif not (a.to_be_deconstructed() or b.to_be_deconstructed()) then
        local ok,msg,retry=connect(a,b,p)
        if not ok and not j.warned then p.print(msg);j.warned=true end
        if ok or not retry then s.waiting[k]=nil end
      end
    end
  end
end
return M
