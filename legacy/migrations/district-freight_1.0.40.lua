local port=require("__interlink-logistics__.endpoints").pipe
local function clear_arrows(marks,entity)
  if not (entity and entity.valid and entity.name==port) then return end
  for i=#marks,1,-1 do
    local mark=marks[i]
    if not mark.valid then
      table.remove(marks,i)
    elseif mark.type=="line" and mark.gap_length==0 then
      mark.destroy()
      table.remove(marks,i)
    end
  end
end
for index,view in pairs(storage.freight_line_views or {}) do
  local route=view.id and storage.routes[view.id]
  clear_arrows(view.marks,route and route.a or storage.pending[index])
end
for _,views in pairs(storage.freight_all_views or {}) do
  for id,marks in pairs(views) do
    local route=storage.routes[id]
    if route then clear_arrows(marks,route.a) end
  end
end
