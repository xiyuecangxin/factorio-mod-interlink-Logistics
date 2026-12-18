local function register(entity, id, icon, tint, ingredients, order, entity_name)
  entity.name = entity_name or id
  entity.localised_name = {"entity-name." .. entity.name}
  entity.localised_description = {"entity-description." .. (id:match("^district%-line") and "district-line" or entity.name)}
  entity.icons = {{icon=icon, tint=tint}}
  entity.icon = nil
  entity.hidden = false
  entity.minable = {mining_time=0.3,result=id}
  entity.fast_replaceable_group = nil
  entity.next_upgrade = nil
  data:extend({entity, {type="item", name=id, icons=entity.icons, subgroup="storage", order="z[district]-"..order,
    stack_size=50, place_result=entity.name, localised_name=entity.localised_name, localised_description=entity.localised_description},
    {type="recipe", name=id, enabled=false, ingredients=ingredients, results={{type="item",name=id,amount=1}}}})
end
local function item(name,amount) return {type="item",name=name,amount=amount} end
data:extend({{type="item",name="district-reserved-slot",hidden=true,hidden_in_factoriopedia=true,
  icon="__core__/graphics/empty.png",icon_size=1,stack_size=1}})
local port=table.deepcopy(data.raw["pipe-to-ground"]["pipe-to-ground"])
port.factoriopedia_simulation=nil
port.fluid_box.pipe_connections={
  {direction=defines.direction.north,position={0,0}},
  {connection_type="linked",linked_connection_id=1}
}
register(port,"district-pipe-port","__base__/graphics/icons/pipe-to-ground.png",{0.4,0.9,1},
  {item("pipe-to-ground",1),item("electronic-circuit",1)},"pipe")
for tier, belt in ipairs({"transport-belt","fast-transport-belt","express-transport-belt"}) do
  local e=table.deepcopy(data.raw["linked-belt"]["linked-belt"])
  e.speed=data.raw["transport-belt"][belt].speed
  e.belt_animation_set=table.deepcopy(data.raw["transport-belt"][belt].belt_animation_set)
  e.allow_side_loading=false
  register(e,"district-line-in-"..tier,data.raw["transport-belt"][belt].icon,{0.45,1,0.6},
    {item(belt,2),item("electronic-circuit",1)},tier.."line")
end
data:extend({
  {type="custom-input",name="district-select-intake",key_sequence="CONTROL + mouse-button-1",consuming="none"},
  {type="custom-input",name="district-confirm-outlet",key_sequence="mouse-button-1",consuming="none"}
})

local function unlock(recipe)
  return {type="unlock-recipe", recipe=recipe}
end

data:extend({
  {
    type="technology", name="district-long-haul",
    icon="__base__/graphics/technology/logistics-1.png", icon_size=256,
    prerequisites={"logistics"},
    effects={unlock("district-line-in-1"),unlock("district-pipe-port")},
    unit={count=25, time=15, ingredients={{"automation-science-pack",1}}}
  },
  {
    type="technology", name="district-distribution",
    icon="__base__/graphics/technology/logistic-system.png", icon_size=256,
    prerequisites={"logistics-2","chemical-science-pack"},
    effects={},
    unit={count=100, time=30, ingredients={
      {"automation-science-pack",1},{"logistic-science-pack",1},{"chemical-science-pack",1}
    }}
  }
})
for tier=2,3 do
  local effects=data.raw.technology["logistics-"..tier].effects
  table.insert(effects,unlock("district-line-in-"..tier))
end

-- Only expose the crafting inventory to the district arm. The silo itself
-- also accepts cargo for launch and can expose that cargo to output arms.
data:extend({{
  type="proxy-container",name="district-silo-input",
  icon="__base__/graphics/icons/rocket-silo.png",icon_size=64,
  flags={"placeable-off-grid","not-on-map","not-blueprintable","not-deconstructable","not-selectable-in-game"},
  hidden=true,hidden_in_factoriopedia=true,selectable_in_game=false,
  collision_box={{-0.2,-0.2},{0.2,0.2}},collision_mask={layers={}},
  draw_inventory_content=false
}})

local function supply_arm(source,name)
  local arm=table.deepcopy(source)
  arm.name=name
  arm.hidden=true
  arm.flags={"placeable-off-grid","not-on-map","not-blueprintable","not-deconstructable","not-flammable","not-upgradable","not-selectable-in-game","not-in-kill-statistics","not-in-made-in"}
  arm.selectable_in_game=false
  arm.minable=nil
  arm.next_upgrade=nil
  arm.fast_replaceable_group=nil
  arm.collision_mask={layers={}}
  arm.allow_custom_vectors=true
  arm.filter_count=math.max(require("filter-count"),arm.filter_count or 0)
  arm.energy_source={type="void"}
  arm.working_sound=nil
  arm.draw_held_item=true
  arm.draw_inserter_arrow=false
  arm.platform_picture={sheet={filename="__core__/graphics/empty.png",width=1,height=1,variation_count=1}}
  for _,part in ipairs({"hand_base_picture","hand_closed_picture","hand_open_picture","hand_base_shadow","hand_closed_shadow","hand_open_shadow"}) do
    arm[part]={filename="__core__/graphics/empty.png",width=1,height=1}
  end
  data:extend({arm})
end
for _,tier in ipairs(require("arm-tiers")) do
  local source=data.raw.inserter[tier.source]
  if source then supply_arm(source,tier.name) end
end

data:extend({{
  type="shortcut",name="district-show-routes",action="lua",toggleable=true,localised_name={"shortcut-name.district-show-routes"},small_icon="__base__/graphics/icons/underground-belt.png",small_icon_size=64,
  order="c[toggles]-z[district-freight]",icon="__base__/graphics/icons/underground-belt.png",icon_size=64
}})

data:extend({{type="custom-input",name="district-cancel-pairing",key_sequence="",linked_game_control="clear-cursor",consuming="none"}})

-- Temporary, collision-free mouse targets while placing a second endpoint.
-- Smaller cells win over larger ones; normal entities keep selection priority.
for priority,size in ipairs({32,8,1}) do
  data:extend({{type="simple-entity",name="district-placement-cell-"..size,
    localised_name={"district-freight.outlet-preview"},hidden=true,
    flags={"placeable-off-grid","not-on-map","not-blueprintable","not-deconstructable","hide-alt-info","not-flammable","not-in-kill-statistics"},
    collision_box={{0,0},{0,0}},collision_mask={layers={}},selection_priority=priority,
    selection_box={{-size/2,-size/2},{size/2,size/2}},max_health=1,
    picture={filename="__core__/graphics/empty.png",size=1}}})
end

for _,repeats in ipairs({1,2,4,8,16,32,64}) do
  data:extend({{type="animation",name="district-flow-"..repeats,
    filename="__interlink-logistics__/graphics/flow-"..repeats..".png",
    width=32*repeats,height=16,frame_count=32,line_length=1,flags={"no-crop"}}})
end

local footprint={filename="__interlink-logistics__/graphics/center-preview.png",size=256,scale=4,flags={"no-crop"}}
data:extend({
  {type="collision-layer",name="district-center-spacing"},
  {type="simple-entity-with-owner",name="district-center-spacing",hidden=true,
   flags={"placeable-off-grid","not-on-map","not-blueprintable","not-deconstructable","not-flammable","not-selectable-in-game","not-in-kill-statistics","not-in-made-in","hide-alt-info"},
   max_health=1,selectable_in_game=false,collision_box={{-31.2,-31.2},{31.2,31.2}},
   collision_mask={layers={["district-center-spacing"]=true},not_colliding_with_itself=true},
   picture={filename="__core__/graphics/empty.png",size=1}}
})

local cache=table.deepcopy(data.raw.container["steel-chest"])
cache.name="district-upgrade-cache"
cache.flags={"placeable-off-grid","not-on-map","not-blueprintable","not-selectable-in-game","hide-alt-info","not-flammable"}
cache.hidden=true;cache.minable={mining_time=0.1,results={}}
cache.inventory_size=520;cache.fast_replaceable_group=nil;cache.next_upgrade=nil
cache.collision_mask={layers={}};cache.collision_box={{0,0},{0,0}};cache.selection_box={{0,0},{0,0}}
cache.picture={filename="__core__/graphics/empty.png",size=1}
data:extend({cache})
for i=1,2 do
  local e=data.raw["linked-belt"]["district-line-in-"..i]
  e.fast_replaceable_group="district-freight-belt"
  if i==1 then e.next_upgrade="district-line-in-"..(i+1) end
end

local station={
  type="simple-entity-with-owner", flags={"placeable-player","player-creation"}, max_health=300,
  placeable_by={item="district-center",count=1}, tile_width=6, tile_height=6,
  collision_box={{-2.8,-2.8},{2.8,2.8}}, selection_box={{-3,-3},{3,3}},
  random_variation_on_create=false,
  radius_visualisation_specification={distance=16,draw_in_cursor=false,
    sprite={filename="__base__/graphics/entity/electric-mining-drill/electric-mining-drill-radius-visualization.png",size=10}}
}
station.collision_mask=table.deepcopy(require("collision-mask-util").get_mask(station))
station.collision_mask.layers["district-duplex-spacing"]=true
local short=table.deepcopy(data.raw["simple-entity-with-owner"]["district-center-spacing"])
short.name="district-duplex-spacing"
short.collision_box={{-29.2,-29.2},{29.2,29.2}}
short.collision_mask.layers={["district-duplex-spacing"]=true}
-- Leave exactly one center footprint free inside its own exclusion area.
for _,strip in ipairs({{"wide",29.2,13.1},{"short",13.1,3}}) do
  local blocker=table.deepcopy(short)
  blocker.name="district-spacing-"..strip[1]
  blocker.collision_box={{-strip[2],-strip[3]},{strip[2],strip[3]}}
  data:extend({blocker})
end
local function sprite(file,w,h,scale,x,y,tint)
  return {filename=file,width=w,height=h,scale=scale,shift={x,y},tint=tint}
end
local steel="__base__/graphics/entity/steel-chest/steel-chest.png"
local radar="__base__/graphics/entity/radar/radar.png"
local blue={0.48,0.8,1}
local art={layers={
 sprite("__interlink-logistics__/graphics/duplex-body.png",384,384,0.5,0,0),
 sprite(radar,196,254,0.38,0,-0.30)
}}
local preview=table.deepcopy(art)
table.insert(preview.layers,1,footprint)
-- Old blueprints can use variation 2. Built centers use variation 3.
station.pictures={preview,table.deepcopy(preview),art}
register(station,"district-center","__base__/graphics/icons/radar.png",{0.65,1,0.85},
  {item("district-air-supply",1),item("district-air-request",1),item("radar",1),item("electronic-circuit",5)},
  "center","district-duplex")
table.insert(data.raw.technology["district-distribution"].effects,unlock("district-center"))
local warehouse=table.deepcopy(data.raw.container["steel-chest"])
warehouse.inventory_type="with_filters_and_bar"
warehouse.quality_affects_inventory_size=false
warehouse.fast_replaceable_group=nil
warehouse.next_upgrade=nil
warehouse.icon=nil

local function module(name,tint)
  local c=table.deepcopy(warehouse)
  c.inventory_size=256
  c.icons={{icon="__base__/graphics/icons/steel-chest.png",tint=tint}}
  c.name=name;c.localised_name={"entity-name."..name};c.localised_description={"entity-description."..name}
  c.minable={mining_time=0.5,result="district-center"}
  c.placeable_by={item="district-center",count=1}
  c.tile_width=3;c.tile_height=6
  c.flags={"placeable-player","player-creation","placeable-off-grid","not-blueprintable","not-deconstructable","not-on-map","hide-alt-info"}
  c.hidden=true;c.selection_priority=100
  c.collision_mask={layers={}}
  c.collision_box={{-1.49,-2.98},{1.49,2.98}};c.selection_box={{-1.49,-3},{1.49,3}}
  c.picture={filename="__core__/graphics/empty.png",size=1}
  return c
end
data:extend({{type="collision-layer",name="district-duplex-spacing"},short,
 module("district-turnover",{1,0.83,0.18}),module("district-dispatch",{0.25,0.55,1})})
data.raw.recipe["district-center"].localised_name=station.localised_name

local function air_chest(role,tint)
  local chest=table.deepcopy(warehouse)
  chest.inventory_size=128
  chest.tile_width=3
  chest.tile_height=3
  chest.collision_box={{-1.35,-1.35},{1.35,1.35}}
  chest.selection_box={{-1.5,-1.5},{1.5,1.5}}
  chest.picture={layers={
    sprite("__interlink-logistics__/graphics/dispatch-pad.png",96,96,1,0,0),
    sprite(steel,64,80,1.32,0,-0.08,tint)
  }}
  register(chest,"district-air-"..role,"__base__/graphics/icons/steel-chest.png",tint,
    {item("steel-chest",2),item("electronic-circuit",4)},"air-"..role)
end
air_chest("supply",{1,0.22,0.18})
air_chest("request",blue)

local station_icons={
  {icon="__interlink-logistics__/graphics/duplex-icon.png",icon_size=64},
  {icon="__base__/graphics/icons/radar.png",icon_size=64,scale=0.22,shift={0,-1}}
}
for _,prototype in ipairs({data.raw.item["district-center"],data.raw.recipe["district-center"],station}) do
  prototype.icon=nil
  prototype.icons=table.deepcopy(station_icons)
end

require("air-prototypes")

table.insert(data.raw.technology["district-distribution"].effects,unlock("district-air-supply"))
table.insert(data.raw.technology["district-distribution"].effects,unlock("district-air-request"))

-- A private native pulse counter for the left warehouse's collection arms.
local counter=table.deepcopy(data.raw["arithmetic-combinator"]["arithmetic-combinator"])
counter.name="district-receipts-counter"
counter.hidden=true
counter.selectable_in_game=false
counter.flags={"placeable-off-grid","not-on-map","not-blueprintable","not-deconstructable","not-selectable-in-game","not-flammable","hide-alt-info","not-in-kill-statistics"}
counter.collision_mask={layers={}}
counter.collision_box={{0,0},{0,0}}
counter.selection_box={{0,0},{0,0}}
counter.minable=nil
counter.fast_replaceable_group=nil
counter.next_upgrade=nil
counter.energy_source={type="void"}
counter.working_sound=nil
counter.water_reflection=nil
counter.draw_circuit_wires=false
for k in pairs(counter) do
  if k=="sprites" or k:match("_sprites$") then
    local empty={filename="__core__/graphics/empty.png",size=1}
    counter[k]={north=empty,south=empty,east=empty,west=empty}
  end
end
data:extend({counter})
