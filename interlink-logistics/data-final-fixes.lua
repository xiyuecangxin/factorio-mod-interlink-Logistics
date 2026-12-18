for _,tier in ipairs(require("arm-tiers")) do
  local arm=data.raw.inserter[tier.name]
  if arm then
    arm.extension_speed=tier.speed
    arm.rotation_speed=0.5
  end
end

-- The engine measures outer fluidbox edges; endpoint placement uses tile centers.
local extent=require("endpoints").extent+1
data.raw["utility-constants"].default.default_pipeline_extent=extent
-- An explicit smaller fluidbox limit would cap every pipe on its network.
local function extend(box)
  if box and box.max_pipeline_extent and box.max_pipeline_extent<extent then box.max_pipeline_extent=extent end
end
for _,group in pairs(data.raw) do
  for _,entity in pairs(group) do
    extend(entity.fluid_box)
    extend(entity.input_fluid_box)
    extend(entity.output_fluid_box)
    if entity.energy_source then extend(entity.energy_source.fluid_box) end
    for _,box in pairs(entity.fluid_boxes or {}) do if type(box)=="table" then extend(box) end end
  end
end

-- Use the actual roboport as the parent, including its inventories, GUI,
-- charging, circuit connectors, network settings and native mining behavior.
local name="district-robot-center"
local port=table.deepcopy(data.raw.roboport.roboport)
local shell=data.raw["simple-entity-with-owner"]["district-duplex"]
port.name=name
-- Both warehouses overlap this roboport. Only the warehouses accept automated transfers.
table.insert(port.flags,"no-automated-item-removal")
table.insert(port.flags,"no-automated-item-insertion")
port.localised_name={"entity-name."..name}
port.localised_description={""}
port.minable={mining_time=0.5,result=name}
port.placeable_by={item=name,count=1}
port.next_upgrade=nil
shell.fast_replaceable_group="district-centers"
port.fast_replaceable_group=shell.fast_replaceable_group
shell.next_upgrade=name
port.surface_conditions=nil
port.tile_width=6;port.tile_height=6
port.collision_box=table.deepcopy(shell.collision_box)
port.collision_mask=table.deepcopy(shell.collision_mask)
port.selection_box={{-1.3,-1.4},{1.3,1.15}}
port.selection_priority=110
port.radius_visualisation_specification=table.deepcopy(shell.radius_visualisation_specification)
port.radius_visualisation_specification.sprite={filename="__interlink-logistics__/graphics/center-preview.png",size=256}
port.radius_visualisation_specification.draw_in_cursor=true
port.radius_visualisation_specification.draw_on_selection=false
port.logistics_radius=25
port.logistics_connection_distance=25
port.construction_radius=55
table.insert(port.base.layers,1,table.deepcopy(shell.pictures[3].layers[1]))
local icons=table.deepcopy(data.raw.item["district-center"].icons)
icons[2]={icon="__base__/graphics/icons/roboport.png",icon_size=64,scale=0.28}
local item=table.deepcopy(data.raw.item["district-center"])
item.name=name;item.place_result=name;item.icons=icons
item.localised_name=port.localised_name;item.localised_description=port.localised_description
port.icons=icons;port.icon=nil
local recipe={type="recipe",name=name,enabled=false,ingredients={
  {type="item",name="district-center",amount=1},{type="item",name="roboport",amount=1}},
  results={{type="item",name=name,amount=1}},energy_required=5}
local tech=table.deepcopy(data.raw.technology["district-distribution"])
tech.name=name;tech.enabled=false;tech.prerequisites={"district-distribution","robotics"}
tech.effects={{type="unlock-recipe",recipe=name}}
tech.icon="__interlink-logistics__/graphics/robot-center-tech.png";tech.icons=nil;tech.icon_size=256
tech.unit={count=100,time=30,ingredients={{"automation-science-pack",1},{"logistic-science-pack",1},{"chemical-science-pack",1}}}
data:extend({port,item,recipe,tech})
