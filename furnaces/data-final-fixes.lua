local function smelts(furnace)
  for _,category in ipairs(furnace.crafting_categories) do
    if category=="smelting" or category:match("%-smelting$") then return true end
  end
  return false
end

local function make_variant(source,item)
  local name="district-selectable-"..source.name
  local label={"district-selectable.name",source.localised_name or {"entity-name."..source.name}}
  local machine=table.deepcopy(source)
  machine.type="assembling-machine"
  machine.name=name
  machine.localised_name=label
  machine.localised_description={"district-selectable.description"}
  machine.ingredient_count=source.source_inventory_size
  machine.max_item_product_count=source.result_inventory_size
  for _,key in ipairs({"source_inventory_size","result_inventory_size","cant_insert_at_source_message_key",
                       "custom_input_slot_tooltip_key","placeable_by","factoriopedia_simulation","next_upgrade"}) do
    machine[key]=nil
  end
  if machine.minable.result==item.name then machine.minable.result=name end
  for _,drop in ipairs(machine.minable.results or {}) do
    if drop.name==item.name then drop.name=name end
  end
  machine.show_recipe_icon=true
  local product=table.deepcopy(item)
  product.name=name
  product.localised_name=label
  product.localised_description=machine.localised_description
  product.place_result=name
  product.order=(item.order or item.name).."-selectable"
  local icons=table.deepcopy(item.icons or {{icon=item.icon,icon_size=item.icon_size or 64}})
  icons[#icons+1]={icon="__base__/graphics/icons/electronic-circuit.png",icon_size=64,scale=0.23,shift={8,8}}
  product.icon=nil;product.icons=icons
  machine.icon=nil;machine.icons=table.deepcopy(icons)
  data:extend({machine,product,{
    type="recipe",name=name,localised_name=label,enabled=true,energy_required=0.5,
    subgroup=item.subgroup or "smelting-machine",order=product.order,
    ingredients={{type="item",name=item.name,amount=1}},results={{type="item",name=name,amount=1}},
    allow_productivity=false,allow_quality=false,allow_as_intermediate=false,auto_recycle=false
  }})
  return name
end

local variants={}
for _,source in pairs(data.raw.furnace) do
  if not source.hidden and source.minable and smelts(source) then
    local item=data.raw.item[source.minable.result or ""]
    if not item then
      for _,drop in ipairs(source.minable.results or {}) do
        local candidate=data.raw.item[drop.name]
        if candidate and candidate.place_result==source.name then item=candidate;break end
      end
    end
    if item and item.place_result==source.name and not item.hidden then
      variants[source.name]=make_variant(source,item)
    end
  end
end
for original,name in pairs(variants) do
  local next_tier=data.raw.furnace[original].next_upgrade
  if next_tier then data.raw["assembling-machine"][name].next_upgrade=variants[next_tier] end
end
