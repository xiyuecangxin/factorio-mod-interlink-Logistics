local center_blueprint=require("center-blueprint")

local M={}
local name="district-center"
local function holding(p)
  local item=p.cursor_stack
  if p.is_cursor_blueprint() then return true end
  if item and item.valid_for_read then
    return item.name==name or item.name=="district-robot-center" or item.type=="copy-paste-tool" or item.type=="cut-paste-tool"
  end
  local ghost=p.cursor_ghost
  return ghost and (ghost.name.name==name or ghost.name.name=="district-robot-center")
end
local function clear(marks)
  -- Older saves stored just the outline as a single LuaRenderObject.
  if marks.object_name then
    if marks.valid then marks.destroy() end
  else
    for _,mark in ipairs(marks) do if mark.valid then mark.destroy() end end
  end
end
local function mark(h,p)
  if p.surface~=h.entity.surface or p.force~=h.entity.force then return end
  h.bounds=h.bounds or {}
  if h.bounds[p.index] then return end
  local pos=h.entity.position
  local function rectangle(filled,color)
    return rendering.draw_rectangle{surface=p.surface,players={p},color=color,
      left_top={pos.x-16,pos.y-16},right_bottom={pos.x+16,pos.y+16},
      filled=filled,width=3,draw_on_ground=filled,render_mode="game"}
  end
  h.bounds[p.index]={rectangle(true,{r=0.30,g=0.045,b=0.022,a=0.30}),
    rectangle(false,{r=0.95,g=0.18,b=0.09,a=0.95})}
end
function M.update(p)
  if not p then return end
  local item=p.cursor_stack
  if item and item.valid_for_read and item.is_blueprint and item.is_blueprint_setup() then
    center_blueprint.prepare(item)
  end
  local show=p.connected and holding(p)
  for _,h in pairs(storage.centers or {}) do
    if h.entity.valid and show and p.surface==h.entity.surface and p.force==h.entity.force then mark(h,p)
    elseif h.bounds and h.bounds[p.index] then
      local r=h.bounds[p.index]
      clear(r)
      h.bounds[p.index]=nil
    end
  end
end
function M.remove(h)
  if h.blocker and h.blocker.valid then h.blocker.destroy() end
  for _,r in pairs(h.bounds or {}) do clear(r) end
  if h.duplex_spacing and h.duplex_spacing.valid then h.duplex_spacing.destroy() end
  for _,b in ipairs(h.spacing_strips or {}) do if b.valid then b.destroy() end end
  h.spacing_strips=nil;h.duplex_spacing=nil;h.blocker=nil;h.bounds=nil
end
function M.install(h)
  M.remove(h)
  local e=h.entity
  if e.type=="simple-entity-with-owner" then e.graphics_variation=3 end
  h.blocker=e.surface.create_entity{name="district-center-spacing",position=e.position,force=e.force,create_build_effect_smoke=false}
  h.blocker.destructible=false
  h.spacing_strips={}
  for _,v in ipairs({{"wide",0,-16.1},{"wide",0,16.1},{"short",-16.1,0},{"short",16.1,0}}) do
    local b=e.surface.create_entity{name="district-spacing-"..v[1],position={e.position.x+v[2],e.position.y+v[3]},force=e.force}
    b.destructible=false
    h.spacing_strips[#h.spacing_strips+1]=b
  end
  for _,p in pairs(game.connected_players) do if holding(p) then mark(h,p) end end
end
return M
