local root="__interlink-logistics__/graphics/"
local airport_item="district-airport"
local category="district-aircraft-solid-fuel"
data:extend({{type="fuel-category",name=category,localised_name={"item-name.solid-fuel"}}})
table.insert(data.raw.item["solid-fuel"].fuel_categories,category)
local artwork={filename=root.."airport.png",width=320,height=320,scale=0.5}
local port={
  type="burner-generator",name="district-solid-airport",
  localised_name={"entity-name.district-airport"},localised_description={"entity-description.district-airport"},
  icon=root.."airport-icon.png",icon_size=64,flags={"placeable-player","player-creation"},
  minable={mining_time=0.8,result=airport_item},max_health=data.raw["storage-tank"]["storage-tank"].max_health,
  tile_width=5,tile_height=5,collision_box={{-2.3,-2.3},{2.3,2.3}},selection_box={{-2.5,-2.5},{2.5,2.5}},
  burner={type="burner",fuel_categories={category},fuel_inventory_size=1,burnt_inventory_size=1,effectivity=1},
  energy_source={type="electric",usage_priority="secondary-output",render_no_network_icon=false},
  max_power_output="1W",animation=artwork,idle_animation=artwork
}
data:extend({port,
 {type="item",name=airport_item,localised_name=port.localised_name,localised_description=port.localised_description,icon=port.icon,icon_size=64,subgroup="storage",order="z[district]-flight",stack_size=10,place_result=port.name},
 {type="recipe",name=airport_item,enabled=false,ingredients={{type="item",name="steel-plate",amount=40},{type="item",name="engine-unit",amount=8},{type="item",name="electronic-circuit",amount=20},{type="item",name="pipe",amount=10}},results={{type="item",name=airport_item,localised_name=port.localised_name,localised_description=port.localised_description,amount=1}}},
 {type="technology",name="district-air-freight",icon=port.icon,icon_size=64,prerequisites={"district-distribution","oil-processing","engine"},effects={{type="unlock-recipe",recipe=airport_item}},unit={count=100,time=30,ingredients={{"automation-science-pack",1},{"logistic-science-pack",1},{"chemical-science-pack",1}}}},
 {type="projectile",name="district-freight-plane",flags={"not-on-map"},hidden=true,acceleration=0,rotatable=true,
 collision_mask={layers={}},animation={filename=root.."plane-flight.png",width=96,height=96,line_length=8,direction_count=32,frame_count=1,scale=0.65},render_layer="air-object"},
 {type="sprite",name="district-parked-plane",filename=root.."plane.png",width=96,height=96,scale=0.55}})

-- Four smaller aprons form a single 7x7 airfield with a shared fuel bay.
local large=table.deepcopy(port)
large.name="district-large-airport"
large.localised_name={"entity-name."..large.name}
large.localised_description={"entity-description."..large.name}
large.tile_width=7;large.tile_height=7
large.collision_box={{-3.3,-3.3},{3.3,3.3}}
large.selection_box={{-3.5,-3.5},{3.5,3.5}}
large.minable.result=large.name
large.animation={layers={}}
local large_icons={}
for _,y in ipairs({-1,1}) do
  for _,x in ipairs({-1,1}) do
    local pad=table.deepcopy(artwork)
    pad.scale=0.35;pad.shift={x*1.75,y*1.75}
    table.insert(large.animation.layers,pad)
    table.insert(large_icons,{icon=port.icon,icon_size=64,scale=0.25,shift={x*8,y*8}})
  end
end
large.idle_animation=table.deepcopy(large.animation)
large.icons=large_icons;large.icon=nil
local large_item=table.deepcopy(data.raw.item[airport_item])
large_item.name=large.name;large_item.place_result=large.name
large_item.icons=large_icons;large_item.icon=nil
large_item.localised_name=large.localised_name;large_item.localised_description=large.localised_description
data:extend({large,large_item,{
  type="recipe",name=large.name,enabled=false,energy_required=2,
  ingredients={{type="item",name=airport_item,amount=4}},
  results={{type="item",name=large.name,amount=1}}
}})
table.insert(data.raw.technology["district-air-freight"].effects,{type="unlock-recipe",recipe=large.name})

local motion=require("air-motion")
local function flight_prototype(name,rate)
  local plane=table.deepcopy(data.raw.projectile["district-freight-plane"])
  plane.name=name
  plane.acceleration=rate
  return plane
end
for level=0,#motion.speed_multipliers do
  local rate=motion.rate(level)
  data:extend({flight_prototype(motion.plane("accelerating",level),rate),
               flight_prototype(motion.plane("braking",level),-rate)})
end

local icons=util.technology_icon_constant_speed(root.."plane.png")
icons[1].icon_size=96
for level=1,#motion.speed_multipliers do
  local gain_percent=string.format("%.0f",100*(motion.rate(level)/motion.rate(0)-1))
  local rail=data.raw.technology["braking-force-"..level]
  local prerequisites={level==1 and "district-air-freight" or motion.tech(level-1)}
  if level==3 then table.insert(prerequisites,"production-science-pack") end
  if level==6 then table.insert(prerequisites,"utility-science-pack") end
  data:extend({{
    type="technology",name=motion.tech(level),upgrade=true,icons=icons,
    localised_name={"technology-name.district-flight-acceleration"},
    localised_description={"technology-description.district-flight-acceleration"},
    prerequisites=prerequisites,unit=table.deepcopy(rail.unit),
    effects={{type="nothing",icon=root.."plane.png",icon_size=96,
      effect_description={"district-freight.flight-acceleration-effect",gain_percent}}}
  }})
end
