local M={}
function M.prepare(bp)
  local entries=bp.get_blueprint_entities() or {}
  local changed=false
  for _,entry in ipairs(entries) do
    if (entry.name=="district-center" or entry.name=="district-duplex") and entry.variation==3 then
      entry.variation=1
      changed=true
    end
  end
  if changed then bp.set_blueprint_entities(entries) end
  return entries
end
return M
