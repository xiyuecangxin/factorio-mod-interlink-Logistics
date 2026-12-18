for _,r in pairs(storage.routes or {}) do
  for _,endpoint in ipairs({{r.a,"input"},{r.b,"output"}}) do
    local e,kind=endpoint[1],endpoint[2]
    if e.valid and e.linked_belt_type~=kind then
      local direction=e.direction
      e.linked_belt_type=kind
      e.direction=direction
    end
  end
end
