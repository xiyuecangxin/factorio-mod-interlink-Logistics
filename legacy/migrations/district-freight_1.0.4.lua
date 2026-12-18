storage.flight_number=0
for id,h in pairs(storage.hands or {}) do
  h.depot_id=id
  storage.flight_number=math.max(storage.flight_number,id)
end
storage.incoming=nil
