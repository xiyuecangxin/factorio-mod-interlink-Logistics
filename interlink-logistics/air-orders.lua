local M={}
local auto=require("auto-orders")
local stock=require("stock")
local limits=require("dispatch-limits")
M.target=stock.order_target
M.request_box="district-air-request"

function M.depot(e)
  if not (e and e.valid and e.object_name=="LuaEntity") then return end
  if e.name==M.request_box then return storage.air_requesters[e.unit_number] end
  if e.name=="district-turnover" then return storage.depots[e.unit_number] end
end

local function capacity(d)
  return #d.entity.get_inventory(defines.inventory.chest)
end
local function quantity(d,value)
  local n=limits.parse(value)
  if n then return math.min(n,capacity(d)) end
end

function M.tags(d)
  local slots={}
  for i,name in pairs(d.orders or {}) do slots[tostring(i)]=name end
  return {district_air_orders=slots,district_air_targets=d.order_targets or {},district_auto_inputs=d.auto_enabled or nil}
end
local panel="district_air_orders"
local width=5

function M.contains(orders,item)
  for _,name in pairs(orders or {}) do if name==item then return true end end
  return false
end

function M.close(p)
  local frame=p.gui.relative[panel]
  if frame then frame.destroy() end
end

local function last_page(d)
  local last=0
  for slot in pairs(d.orders or {}) do last=math.max(last,slot) end
  return math.ceil(last/width)+1
end

function M.show(p,d,page)
  M.close(p)
  page=math.min(math.max(1,page or 1),last_page(d))
  local frame=p.gui.relative.add{type="frame",name=panel,direction="vertical",
    caption={"district-freight.air-orders"},tags={page=page},
    anchor={gui=defines.relative_gui_type.container_gui,position=defines.relative_gui_position.right}}
  if d.entity.name=="district-turnover" then
    local h=storage.centers[d.center]
    if h and h.entity.name=="district-duplex" and h.entity.force.technologies["district-robot-center"].researched then
      frame.add{type="button",caption={"district-freight.upgrade-port"},tags={district_upgrade_port=true}}
    end
    frame.add{type="checkbox",name="auto_inputs",caption={"district-freight.auto-inputs"},state=d.auto_enabled==true,
      tooltip={"district-freight.auto-inputs-tip"},tags={district_auto_inputs=true}}
  end
  local row=frame.add{type="table",name="order_grid",column_count=width}
  for i=1,width do
    local slot=(page-1)*width+i
    local button=row.add{type="choose-elem-button",name="order_"..slot,elem_type="item",tags={district_order=slot}}
    button.elem_value=(d.orders or {})[slot]
  end
  for i=1,width do
    local slot=(page-1)*width+i
    local name=(d.orders or {})[slot]
    local field=row.add{type="textfield",name="quantity_"..slot,numeric=true,allow_decimal=false,allow_negative=false,
      enabled=name~=nil,text=name and tostring(M.target(d,name)) or "",tags={district_order_quantity=slot},
      tooltip={"district-freight.order-quantity",capacity(d)}}
    field.style.width=40
  end
  local nav=frame.add{type="flow",direction="horizontal"}
  nav.add{type="button",caption="<",enabled=page>1,tags={district_order_page=page-1}}
  nav.add{type="label",caption={"district-freight.order-page",page}}
  nav.add{type="button",caption=">",enabled=page<last_page(d),tags={district_order_page=page+1}}
  frame.add{type="label",caption={"district-freight.order-stock"}}
end

local function opened(p)
  return M.depot(p.opened)
end

function M.toggle_auto(ev)
  local field=ev.element
  if not (field.valid and field.tags.district_auto_inputs) then return false end
  local d=opened(game.get_player(ev.player_index))
  if d and d.entity.name=="district-turnover" then
    auto.set(d,field.state)
    stock.assign(d,true)
    for _,p in pairs(game.connected_players) do
      local frame=p.gui.relative[panel]
      if frame and opened(p)==d then frame.auto_inputs.state=field.state end
    end
  end
  return true
end

function M.edit(ev)
  local slot=ev.element.tags.district_order
  if not slot then return false end
  local p=game.get_player(ev.player_index)
  local d=opened(p)
  if not d then return true end
  local item=ev.element.elem_value
  d.orders=d.orders or {}
  if item and M.contains(d.orders,item) and d.orders[slot]~=item then
    ev.element.elem_value=d.orders[slot]
    return true
  end
  local previous=d.orders[slot]
  if previous and previous~=item and d.order_targets then d.order_targets[previous]=nil end
  d.orders[slot]=item
  stock.assign(d,true)
  for _,viewer in pairs(game.connected_players) do
    local frame=viewer.gui.relative[panel]
    if frame and opened(viewer)==d then M.show(viewer,d,frame.tags.page) end
  end
  return true
end

function M.edit_quantity(ev)
  local field=ev.element
  local slot=field and field.valid and field.tags.district_order_quantity
  if not slot then return false end
  local p=game.get_player(ev.player_index)
  local d=opened(p)
  local name=d and d.orders and d.orders[slot]
  if not name then return true end
  local n=quantity(d,field.text)
  if not n then
    if ev.name==defines.events.on_gui_confirmed then field.text=tostring(M.target(d,name)) end
    return true
  end
  if tostring(n)~=field.text then field.text=tostring(n) end
  if n~=M.target(d,name) then
    d.order_targets=d.order_targets or {}
    d.order_targets[name]=n
    stock.assign(d,true)
    for _,viewer in pairs(game.connected_players) do
      local frame=viewer.gui.relative[panel]
      if viewer~=p and frame and opened(viewer)==d then
        local other=frame.order_grid["quantity_"..slot]
        if other then other.text=tostring(n) end
      end
    end
  end
  return true
end

script.on_event(defines.events.on_gui_click,function(ev)
  if ev.element.valid and ev.element.tags.district_upgrade_port then
    local p=game.get_player(ev.player_index)
    local d=opened(p)
    if d then M.upgrade_center(p,d) end
    return
  end
  local page=ev.element.valid and ev.element.tags.district_order_page
  if not page then return end
  local p=game.get_player(ev.player_index)
  local d=opened(p)
  if d then M.show(p,d,page) end
end)

function M.restore(d,tags)
  if not tags then return end
  if tags.district_auto_inputs==true and d.entity.name=="district-turnover" then auto.set(d,true) end
  if type(tags.district_air_orders)~="table" then
    if d.auto_enabled then stock.assign(d) end
    return
  end
  d.orders={}
  d.order_targets={}
  local targets=tags.district_air_targets
  for key,name in pairs(tags.district_air_orders) do
    local i=tonumber(key)
    if i and i>=1 and i%1==0 and type(name)=="string" and prototypes.item[name] and not M.contains(d.orders,name) then
      d.orders[i]=name
      if type(targets)=="table" then d.order_targets[name]=quantity(d,targets[name]) end
    end
  end
  stock.assign(d,true)
end
return M
