
local M={left="district-turnover",right="district-dispatch",name="district-duplex",advanced="district-robot-center"}
function M.is_center(n) return n==M.name or n==M.advanced or n=="district-center" end
local hand={}
function M.prebuild(ev,player)
  local stack=player.cursor_stack
  hand[player.index]=nil
  if stack and stack.valid_for_read and (stack.name=="district-center" or stack.name==M.advanced) then
    hand[player.index]={tick=ev.tick,pos=ev.position,surface=player.surface_index,
      target=stack.name=="district-center" and M.name or M.advanced}
  end
end
function M.replacement_target(ev)
  local e=ev.entity
  if e.to_be_upgraded() then
    local target=e.get_upgrade_target()
    if target and M.is_center(target.name) then return target.name end
  end
  local action=hand[ev.player_index]
  if action and action.tick==ev.tick and action.surface==e.surface_index
    and math.abs(action.pos.x-e.position.x)<=0.5 and math.abs(action.pos.y-e.position.y)<=0.5 then
    return action.target
  end
end
function M.mount(h)
  if not M.is_center(h.entity.name) then return end
  local e=h.entity
  storage.station_parts=storage.station_parts or {}
  for _,name in ipairs({M.left,M.right}) do
    local pos={x=e.position.x+(name==M.left and -1.5 or 1.5),y=e.position.y}
    local part=e.surface.find_entity(name,pos) or e.surface.create_entity{name=name,position=pos,force=e.force,quality=e.quality.name}
    part.destructible=false
    h[name]=part
    storage.station_parts[part.unit_number]=e.unit_number
  end
end
function M.move(h)
  for _,name in ipairs({M.left,M.right}) do
    local p=h[name]
    if p and p.valid then
      local e=h.entity
      p.teleport({e.position.x+(name==M.left and -1.5 or 1.5),e.position.y},e.surface)
    end
  end
end
function M.unmount(h,buffer)
  for _,name in ipairs({M.left,M.right}) do
    local p=h[name]
    if p and p.valid then
      storage.station_parts[p.unit_number]=nil
      local inv=p.get_inventory(defines.inventory.chest)
      for i=1,#inv do
        local stack=inv[i]
        if stack.valid_for_read then
          local n=buffer and buffer.insert(stack) or 0
          if n<stack.count then
            stack.count=stack.count-n
            p.surface.spill_item_stack{position=p.position,stack=stack,force=p.force,allow_belts=false,
              max_radius=8,use_start_position_on_failure=true}
          end
          stack.clear()
        end
      end
      if not buffer or p~=h.mined_part then p.destroy() end
    end
  end
end
return M
