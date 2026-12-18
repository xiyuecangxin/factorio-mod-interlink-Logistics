local palette=require("__interlink-logistics__.route-colors")
local function recolor(marks,anchor)
  if not (anchor and anchor.valid) then return end
  local color=palette[anchor.name]
  if not color then return end
  for _,mark in ipairs(marks) do
    if mark.valid then mark.color=color end
  end
end
for index,view in pairs(storage.freight_line_views or {}) do
  local route=view.id and storage.routes[view.id]
  recolor(view.marks,route and route.a or storage.pending[index])
end
for _,views in pairs(storage.freight_all_views or {}) do
  for id,marks in pairs(views) do
    local route=storage.routes[id]
    if route then recolor(marks,route.a) end
  end
end
