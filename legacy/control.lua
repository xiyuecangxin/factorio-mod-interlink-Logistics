-- Only the old mod ID can read its own per-save storage.
remote.add_interface("interlink-legacy", {
  has_data = function() return storage.depots ~= nil end,
  take = function()
    if not storage.depots then return end
    local state = {}
    for key,value in pairs(storage) do
      state[key] = value
      storage[key] = nil
    end
    return state
  end
})
