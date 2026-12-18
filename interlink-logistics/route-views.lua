local center_view=require("center-view")
local endpoints=require("endpoints")
local palette=require("route-colors")
local placement=require("placement")
local M={}
local shortcut="district-show-routes"
local function erase(marks)
  for _,mark in ipairs(marks or {}) do
    if mark.valid then mark.destroy() end
  end
end
local function clear_view(index)
  local views=storage.freight_line_views
  local view=views and views[index]
  if not view then return end
  erase(view.marks)
  views[index]=nil
end

function M.remove(id)
  for _,routes in pairs(storage.freight_all_views or {}) do
    erase(routes[id])
    routes[id]=nil
  end
  for index,view in pairs(storage.freight_line_views or {}) do
    if view.id==id then clear_view(index) end
  end
end

local function draw_connection(p,a,b,width,delay)
  if a.force~=p.force then return end
  local dx,dy=b.position.x-a.position.x,b.position.y-a.position.y
  local length=endpoints.length(dx,dy)
  if length==0 then return end
  dx,dy=dx/length,dy/length
  local color=palette[a.name]
  local marks={}
  local function line(from,to,dashed)
    marks[#marks+1]=rendering.draw_line{surface=a.surface,players={p},color=color,width=width,
      from=from,to=to,dash_length=dashed and 0.5 or nil,gap_length=dashed and 0.3 or nil}
  end
  line(a,b,true)
  for _,e in ipairs({a,b}) do
    marks[#marks+1]=rendering.draw_circle{surface=a.surface,players={p},target=e,color=color,width=width,radius=0.46}
  end
  if a.name~=endpoints.pipe then
    -- One animated strip per visible route. Factorio advances its frames.
    local repeats=1
    while repeats<64 and length>7*repeats do repeats=repeats*2 end
    if not delay then
      local belt=endpoints.belts[tonumber(a.name:sub(-1))]
      delay=endpoints.delay(length,prototypes.entity[belt].belt_speed)
    end
    marks[#marks+1]=rendering.draw_animation{
      animation="district-flow-"..repeats,target={entity=a,offset={dx*length/2,dy*length/2}},
      surface=a.surface,players={p},tint=color,orientation=(math.atan2(dy,dx)/(2*math.pi))%1,
      sprite_width=length,sprite_height=width==3 and 0.53 or 0.39,
      animation_speed=32*repeats/delay,render_layer="light-effect"
    }
  end
  return marks
end
local function draw(p,id)
  local r=storage.routes[id]
  if r and r.a.valid and r.b.valid then return draw_connection(p,r.a,r.b,1.5,r.delay) end
end
function M.preview(p)
  local a=storage.pending[p.index]
  if not a or not a.valid or a.surface~=p.surface or a.force~=p.force then return end
  clear_view(p.index)
  local cell=placement.target(p,a)
  local b=cell or p.selected
  local marks
  if b and b~=a and (cell or (b.name==a.name and b.force==a.force and not storage.by_end[b.unit_number]))
    and endpoints.in_range(a.name,b.position.x-a.position.x,b.position.y-a.position.y) then
    marks=draw_connection(p,a,b,3)
  else
    marks={rendering.draw_circle{surface=a.surface,players={p},target=a,color=palette[a.name],width=3,radius=0.46}}
  end
  storage.freight_line_views=storage.freight_line_views or {}
  storage.freight_line_views[p.index]={marks=marks}
end
function M.hover(p,id)
  clear_view(p.index)
  if not id or (storage.freight_all_views or {})[p.index] then return end
  local marks=draw(p,id)
  if marks then
    storage.freight_line_views=storage.freight_line_views or {}
    storage.freight_line_views[p.index]={id=id,marks=marks}
  end
end
function M.add(id)
  for index,routes in pairs(storage.freight_all_views or {}) do
    routes[id]=draw(game.get_player(index),id)
  end
end
local function reset(index)
  clear_view(index)
  local views=storage.freight_all_views
  if views and views[index] then
    for _,marks in pairs(views[index]) do erase(marks) end
    views[index]=nil
  end
end
function M.toggle(p,enabled)
  reset(p.index)
  p.set_shortcut_toggled(shortcut,enabled)
  if enabled then
    storage.freight_all_views=storage.freight_all_views or {}
    local routes={}
    storage.freight_all_views[p.index]=routes
    for id in pairs(storage.routes) do routes[id]=draw(p,id) end
  elseif p.selected and p.selected.unit_number then
    M.hover(p,storage.by_end[p.selected.unit_number])
  end
end
script.on_event(defines.events.on_lua_shortcut,function(ev)
  if ev.prototype_name~=shortcut then return end
  local p=game.get_player(ev.player_index)
  M.toggle(p,not p.is_shortcut_toggled(shortcut))
  M.preview(p)
end)
script.on_event(defines.events.on_player_changed_force,function(ev)
  center_view.update(game.get_player(ev.player_index))
  local p=game.get_player(ev.player_index)
  M.toggle(p,p.is_shortcut_toggled(shortcut))
end)
M.clear_hover=clear_view
M.reset=reset
return M
