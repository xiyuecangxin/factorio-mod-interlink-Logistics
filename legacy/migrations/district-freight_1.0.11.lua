for _,depot in pairs(storage.depots or {}) do
  for _,link in pairs(depot.links or {}) do
    if link.stack_arm and link.arm.valid then
      local arm=link.arm
      arm.use_filters=false
      for slot=1,arm.filter_slot_count do arm.set_filter(slot,nil) end
    end
    link.blocked_items=nil
    link.stack_arm=nil
  end
end
