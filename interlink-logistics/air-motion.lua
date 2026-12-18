local M={acceleration=0.004}
local prefix="district-flight-acceleration-"
-- On an equal-distance acceleration/braking profile, flight time scales with
-- the inverse square root of acceleration. Balance research in flight speed.
M.speed_multipliers={[0]=1,1.2,1.5,1.8,2.1,2.4,2.7,3}
function M.rate(level)
  return M.acceleration*M.speed_multipliers[level]^2
end
function M.tech(level) return prefix..level end
function M.plane(phase,level)
  local base="district-plane-"..phase
  if level==0 then return base end
  return base.."-"..level
end
local function researched_level(force)
  for level=#M.speed_multipliers,1,-1 do
    if force.technologies[M.tech(level)].researched then return level end
  end
  return 0
end

local function distance(a,b)
  local x,y=a.x-b.x,a.y-b.y
  return math.sqrt(x*x+y*y)
end

local function fly(f,name,from,speed)
  return f.surface.create_entity{name=name,force=f.force,position=from,target=f.position,speed=speed,
    max_range=distance(from,f.position)+1}
end

function M.start(f,from,tick)
  local length=distance(from,f.position)
  f.motion=nil
  f.visual=nil
  f.due=tick+1
  if length==0 then return end
  -- Keep the native projectile and the braking calculation at the same tier
  -- for this leg, including when research finishes while the aircraft is aloft.
  local level=researched_level(f.force)
  f.motion_level=level
  local rate=M.rate(level)
  f.visual=fly(f,M.plane("accelerating",level),from,rate/2)
  f.motion="accelerating"
  -- The two equal-distance halves meet at v = sqrt(a * length).
  -- Air logistics is scheduled every five ticks.
  local half_time=math.sqrt(length/rate)
  f.due=tick+5*math.max(1,math.floor(half_time/5+0.5))
end

function M.in_transit(f,tick)
  if tick<f.due then return true end
  -- Legs already in flight in 1.0.58 keep their original arrival deadline.
  if not f.motion or not (f.visual and f.visual.valid) then return false end
  local pos=f.visual.position
  local remaining=distance(pos,f.position)
  if remaining==0 then return false end
  -- Compensate for the discrete velocity step and fixed-point map coordinates.
  local level=f.motion_level or 0
  local rate=M.rate(level)
  local speed=math.sqrt(2*rate*remaining)+rate/2+math.sqrt(2)/256
  if f.motion=="accelerating" then
    f.visual.destroy()
    f.visual=fly(f,M.plane("braking",level),pos,speed)
    f.motion="braking"
  else
    f.visual.speed=speed
  end
  -- The engine integrates acceleration each tick. Check more often only on
  -- final approach, and let the native arrival trigger the cargo handoff.
  f.due=tick+math.max(1,math.min(60,math.floor(speed/rate)-20))
  return true
end
return M
