for _,r in pairs(storage.routes) do
  if r.a.valid and r.b.valid then
    r.a_id,r.b_id=r.a.unit_number,r.b.unit_number
    r.origin,r.surface=r.a.position,r.a.surface
    r.belt=({"transport-belt","fast-transport-belt","express-transport-belt"})[tonumber(r.a.name:sub(-1))]
  end
end
