local endpoints=require("endpoints")
local M={}
local prefix="district-placement-cell-"
local function remove(group)
  for _,e in ipairs(group or {}) do
    if e.valid then e.destroy() end
  end
end
function M.stop(index)
  local states=storage.freight_placement_cells
  local s=states and states[index]
  if not s then return end
  states[index]=nil
  remove(s.tiles)
  remove(s.blocks)
  remove(s.chunks)
end
local function cell(s,group,x,y,size)
  local e=s.anchor.surface.create_entity{name=prefix..size,position={x+size/2,y+size/2},
    force="neutral",create_build_effect_smoke=false}
  if e then e.destructible=false;group[#group+1]=e end
end
local function block(s,pos)
  local x,y=math.floor(pos.x/8)*8,math.floor(pos.y/8)*8
  if x==s.tx and y==s.ty then return end
  remove(s.tiles)
  s.tiles={}
  s.tx,s.ty=x,y
  for i=x,x+7 do for j=y,y+7 do cell(s,s.tiles,i,j,1) end end
end
local function chunk(s,pos)
  local x,y=math.floor(pos.x/32)*32,math.floor(pos.y/32)*32
  if x==s.cx and y==s.cy then return end
  remove(s.blocks)
  s.blocks={}
  s.cx,s.cy=x,y
  for i=x,x+31,8 do for j=y,y+31,8 do cell(s,s.blocks,i,j,8) end end
end
local function cover(s,a,center)
  local pos=center
  local cx,cy=math.floor(pos.x/32),math.floor(pos.y/32)
  remove(s.chunks)
  s.chunks={}
  s.grid_x,s.grid_y=cx,cy
  for i=cx-16,cx+16 do
    for j=cy-16,cy+16 do
      local x,y=i*32,j*32
      local dx=math.max(x-pos.x,pos.x-x-32,0)
      local dy=math.max(y-pos.y,pos.y-y-32,0)
      if (a.name==endpoints.pipe or dx+dy<=512) and a.surface.is_chunk_generated{i,j} then
        cell(s,s.chunks,x,y,32)
      end
    end
  end
end
local function begin(p,a)
  M.stop(p.index)
  storage.freight_placement_cells=storage.freight_placement_cells or {}
  local s={anchor=a,chunks={}}
  storage.freight_placement_cells[p.index]=s
  local pos=a.position
  cover(s,a,pos)
  chunk(s,pos)
  block(s,pos)
  return s
end
function M.refresh_pipe_views()
  for index,s in pairs(storage.freight_placement_cells or {}) do
    if s.anchor.valid and s.anchor.name==endpoints.pipe then
      local p=game.get_player(index)
      if p and p.surface==s.anchor.surface then
        local pos=p.position
        if math.abs(math.floor(pos.x/32)-s.grid_x)>8 or math.abs(math.floor(pos.y/32)-s.grid_y)>8 then
          cover(s,s.anchor,pos)
        end
      end
    end
  end
end
function M.target(p,a)
  local item=p.cursor_stack
  local placing=(item and item.valid_for_read and item.name==a.name)
    or (p.cursor_ghost and p.cursor_ghost.name==a.name)
  if not placing then M.stop(p.index);return nil end
  local s=(storage.freight_placement_cells or {})[p.index]
  if not s or s.anchor~=a then s=begin(p,a) end
  local e=p.selected
  if not e or not e.valid or e==a then return nil end
  local size=tonumber(e.name:match("^district%-placement%-cell%-(%d+)$"))
  if size==32 then chunk(s,e.position);return nil end
  if size==8 then block(s,e.position);return nil end
  if size==1 then return e end
end
return M
