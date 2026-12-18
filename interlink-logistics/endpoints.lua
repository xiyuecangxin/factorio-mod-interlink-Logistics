local M={pipe="district-pipe-port",extent=65536}
function M.is_name(name)
  return name==M.pipe or name:match("^district%-line%-in%-%d$")~=nil
end
function M.in_range(name,dx,dy)
  dx,dy=math.abs(dx),math.abs(dy)
  if name==M.pipe then return math.max(dx,dy)<=M.extent end
  return dx+dy<=512
end
M.belts={"transport-belt","fast-transport-belt","express-transport-belt"}
function M.length(dx,dy)
  return math.sqrt(dx*dx+dy*dy)
end
function M.delay(length,speed)
  return math.ceil(length/speed)
end
return M
