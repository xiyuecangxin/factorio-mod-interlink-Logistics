-- 1.0.1 flights were purely decorative: their items are already at the destination.
for _,flight in pairs(storage.throws or {}) do
  if flight.sprite.valid then flight.sprite.destroy() end
end
storage.throws=nil
if storage.scratch and storage.scratch.valid then storage.scratch.destroy() end
storage.scratch=nil
storage.hands=storage.hands or {}
storage.incoming=storage.incoming or {}
