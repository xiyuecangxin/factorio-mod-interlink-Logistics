for _,depot in pairs(storage.depots or {}) do
  for _,link in pairs(depot.links or {}) do
    if link.item_sprite and link.item_sprite.valid then link.item_sprite.destroy() end
    link.item_sprite=nil
    link.line=nil
    link.showing=nil
    link.progress=nil
    link.item_name=nil
  end
end
