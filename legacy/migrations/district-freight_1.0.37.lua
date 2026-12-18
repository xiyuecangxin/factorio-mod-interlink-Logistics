local function thin(marks)
  for _,mark in ipairs(marks) do
    if mark.valid then mark.width=1.5 end
  end
end
for _,view in pairs(storage.freight_line_views or {}) do
  if view.id then thin(view.marks) end
end
for _,routes in pairs(storage.freight_all_views or {}) do
  for _,marks in pairs(routes) do thin(marks) end
end
