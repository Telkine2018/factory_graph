local commons = require("scripts.commons")
local tools = require("scripts.tools")
local translations = require("scripts.translations")

local virtual_recipes = {}

---@class VirtualRecipeDef
---@field name string
---@field virtual_type string
---@field virtual_entity string
---@field virtual_fluid string?
---@field energy number
---@field ingredients {type:string, name:string, amount:number}[]
---@field products {type:string, name:string, amount:number, amount_min?:number, amount_max?:number, independent_probability?:number}[]
---@field machine_types string[]

local seed_by_plant_cache

---@return {[string]:string}
local function get_seed_by_plant()
    if not seed_by_plant_cache then
        seed_by_plant_cache = {}
        for item_name, item in pairs(prototypes.item) do
            if item.plant_result then
                seed_by_plant_cache[item.plant_result.name] = item_name
            end
        end
    end
    return seed_by_plant_cache
end

---@param resource LuaEntityPrototype
---@return VirtualRecipeDef?
local function build_resource_def(resource)
    local minable = resource.mineable_properties
    if not (minable and minable.minable and minable.products and #minable.products > 0) then
        return nil
    end
    local is_fluid = false
    for _, p in pairs(minable.products) do
        if p.type == "fluid" then
            is_fluid = true
            break
        end
    end
    local vtype = is_fluid and "pumpjack" or "mining"
    local ingredients = {}
    if minable.required_fluid and minable.fluid_amount and minable.fluid_amount > 0 then
        table.insert(ingredients, {
            type = "fluid",
            name = minable.required_fluid,
            amount = minable.fluid_amount / 10
        })
    end
    local products = {}
    for _, p in pairs(minable.products) do
        if p.type ~= "research-progress" then
            table.insert(products, {
                type = p.type,
                name = p.name,
                amount = p.amount,
                amount_min = p.amount_min,
                amount_max = p.amount_max,
                independent_probability = p.probability or 1
            })
        end
    end
    if #products == 0 then return nil end

    return {
        name = vtype .. "/" .. resource.name,
        virtual_type = vtype,
        virtual_entity = resource.name,
        virtual_fluid = minable.required_fluid,
        energy = minable.mining_time or 1,
        ingredients = ingredients,
        products = products,
        machine_types = { "mining-drill" }
    }
end

---@param fluid_name string
---@return VirtualRecipeDef?
local function build_offshore_pump_def(fluid_name)
    local fluid = prototypes.fluid[fluid_name]
    if not fluid then return nil end
    return {
        name = "offshore-pump/" .. fluid_name,
        virtual_type = "offshore-pump",
        virtual_entity = fluid_name,
        energy = 1,
        ingredients = {},
        products = { { type = "fluid", name = fluid_name, amount = 1 } },
        machine_types = { "offshore-pump" }
    }
end

---@param plant LuaEntityPrototype
---@return VirtualRecipeDef?
local function build_agriculture_def(plant)
    local minable = plant.mineable_properties
    if not (minable and minable.minable and minable.products and #minable.products > 0) then
        return nil
    end
    local seeds = get_seed_by_plant()
    local seed_name = seeds[plant.name]
    local ingredients = {}
    if seed_name then
        table.insert(ingredients, { type = "item", name = seed_name, amount = 1 })
    end
    local products = {}
    for _, p in pairs(minable.products) do
        if p.type ~= "research-progress" then
            table.insert(products, {
                type = p.type,
                name = p.name,
                amount = p.amount,
                amount_min = p.amount_min,
                amount_max = p.amount_max,
                independent_probability = p.probability or 1
            })
        end
    end
    if #products == 0 then return nil end
    local growth_ticks = plant.growth_ticks or 18000
    return {
        name = "agriculture/" .. plant.name,
        virtual_type = "agriculture",
        virtual_entity = plant.name,
        energy = growth_ticks / 60,
        ingredients = ingredients,
        products = products,
        machine_types = { "agricultural-tower" }
    }
end

---@param item_name string
---@return VirtualRecipeDef?
local function build_spoilage_def(item_name)
    local item = prototypes.item[item_name]
    if not item or not item.spoil_result then return nil end
    local spoil_ticks = item.get_spoil_ticks and item.get_spoil_ticks() or 3600
    if not spoil_ticks or spoil_ticks <= 0 then spoil_ticks = 3600 end
    return {
        name = "spoil/" .. item_name,
        virtual_type = "spoilage",
        virtual_entity = item_name,
        energy = spoil_ticks / 60,
        ingredients = { { type = "item", name = item_name, amount = 1 } },
        products = { { type = "item", name = item.spoil_result.name, amount = 1 } },
        machine_types = {}
    }
end

---@param name string
---@return VirtualRecipeDef?
function virtual_recipes.get_def(name)
    local prefix, target = string.match(name, "^([^/]+)/(.+)$")
    if not prefix or not target then return nil end

    if prefix == "offshore-pump" then
        return build_offshore_pump_def(target)
    elseif prefix == "mining" or prefix == "pumpjack" then
        local resource = prototypes.entity[target]
        if resource and resource.type == "resource" then
            return build_resource_def(resource)
        end
    elseif prefix == "agriculture" then
        local plant = prototypes.entity[target]
        if plant and plant.type == "plant" then
            return build_agriculture_def(plant)
        end
    elseif prefix == "spoil" then
        return build_spoilage_def(target)
    end
    return nil
end

---@param pump_proto LuaEntityPrototype
---@return LuaFluidPrototype?
local function get_pump_fluid_filter(pump_proto)
    if pump_proto.fluidbox_prototypes then
        for _, fb in pairs(pump_proto.fluidbox_prototypes) do
            if fb.filter then
                return fb.filter
            end
        end
    end
    return nil
end

---@param product_name string
---@param action integer?
---@return VirtualRecipeDef[]
function virtual_recipes.find_for_product(product_name, action)
    local results = {}
    local ptype, pname = string.match(product_name, "^([^/]+)/([^/]+)")
    if not ptype or not pname then return results end

    local want_producer = (not action or action == 1 or action == 4 or action == 2)
    local want_consumer = (not action or action == 1 or action == 3)

    if want_producer then
        if ptype == "fluid" then
            local pumps = prototypes.get_entity_filtered { { filter = "type", type = "offshore-pump" } }
            for _, pump in pairs(pumps) do
                local filter = get_pump_fluid_filter(pump)
                if (filter and filter.name == pname) or (not filter and pname == "water") then
                    local def = build_offshore_pump_def(pname)
                    if def then table.insert(results, def) end
                    break
                end
            end
        end

        local resources = prototypes.get_entity_filtered { { filter = "type", type = "resource" } }
        for _, resource in pairs(resources) do
            local minable = resource.mineable_properties
            if minable and minable.minable and minable.products then
                for _, p in pairs(minable.products) do
                    if p.type == ptype and p.name == pname then
                        local def = build_resource_def(resource)
                        if def then table.insert(results, def) end
                        break
                    end
                end
            end
        end

        local plants = prototypes.get_entity_filtered { { filter = "type", type = "plant" } }
        for _, plant in pairs(plants) do
            local minable = plant.mineable_properties
            if minable and minable.minable and minable.products then
                for _, p in pairs(minable.products) do
                    if p.type == ptype and p.name == pname then
                        local def = build_agriculture_def(plant)
                        if def then table.insert(results, def) end
                        break
                    end
                end
            end
        end

        if ptype == "item" then
            for item_name, item in pairs(prototypes.item) do
                if item.spoil_result and item.spoil_result.name == pname then
                    local def = build_spoilage_def(item_name)
                    if def then table.insert(results, def) end
                end
            end
        end
    end

    if want_consumer then
        if ptype == "fluid" then
            local resources = prototypes.get_entity_filtered { { filter = "type", type = "resource" } }
            for _, resource in pairs(resources) do
                local minable = resource.mineable_properties
                if minable and minable.minable and minable.required_fluid == pname then
                    local def = build_resource_def(resource)
                    if def then table.insert(results, def) end
                end
            end
        elseif ptype == "item" then
            local item = prototypes.item[pname]
            if item then
                if item.spoil_result then
                    local def = build_spoilage_def(pname)
                    if def then table.insert(results, def) end
                end
                if item.plant_result then
                    local def = build_agriculture_def(item.plant_result)
                    if def then table.insert(results, def) end
                end
            end
        end
    end

    return results
end

---@param def VirtualRecipeDef
---@param machine_proto LuaEntityPrototype
---@return boolean
function virtual_recipes.machine_supports_def(def, machine_proto)
    if def.virtual_type == "offshore-pump" then
        if machine_proto.type ~= "offshore-pump" then return false end
        local filter = get_pump_fluid_filter(machine_proto)
        if filter then
            return filter.name == def.virtual_entity
        end
        return true
    elseif def.virtual_type == "mining" or def.virtual_type == "pumpjack" then
        if machine_proto.type ~= "mining-drill" then return false end
        local resource = prototypes.entity[def.virtual_entity]
        if not resource then return false end
        local cats = machine_proto.resource_categories
        if cats and resource.resource_category then
            return cats[resource.resource_category] == true
        end
        return false
    elseif def.virtual_type == "agriculture" then
        return machine_proto.type == "agricultural-tower"
    end
    return false
end

---@param def VirtualRecipeDef
---@return LuaEntityPrototype[]
function virtual_recipes.get_machines_for_def(def)
    local result = {}
    if not def.machine_types or #def.machine_types == 0 then
        return result
    end
    local filters = {}
    for _, t in pairs(def.machine_types) do
        table.insert(filters, { filter = "type", type = t })
    end
    local entities = prototypes.get_entity_filtered(filters)
    for _, entity in pairs(entities) do
        if not entity.hidden and virtual_recipes.machine_supports_def(def, entity) then
            table.insert(result, entity)
        end
    end
    return result
end

---@param player LuaPlayer
---@param grecipe GRecipe
---@return LocalisedString
function virtual_recipes.get_localised_name(player, grecipe)
    local vtype = grecipe.virtual_type
    local ventity = grecipe.virtual_entity
    if vtype == "offshore-pump" then
        return translations.get_fluid_name(player.index, ventity) or { "fluid-name." .. ventity }
    elseif vtype == "mining" then
        local prefix_label = translations.get_translation(player.index, "virtual", "mining-prefix")
        if not prefix_label or prefix_label == "" then prefix_label = "Mining:" end
        local name = translations.get_entity_name(player.index, ventity)
        return prefix_label .. " " .. (name and name ~= "" and name or ventity)
    elseif vtype == "pumpjack" or vtype == "agriculture" then
        local name = translations.get_entity_name(player.index, ventity)
        if name and name ~= "" then
            return name
        end
        return { "entity-name." .. ventity }
    elseif vtype == "spoilage" then
        local prefix_label = translations.get_translation(player.index, "virtual", "spoil-prefix")
        if not prefix_label or prefix_label == "" then prefix_label = "Spoil:" end
        local name = translations.get_item_name(player.index, ventity)
        return prefix_label .. " " .. (name and name ~= "" and name or ventity)
    end
    return grecipe.name
end

---@param show_hidden boolean?
---@return VirtualRecipeDef[]
function virtual_recipes.get_all(show_hidden)
    local results = {}
    local seen = {}

    local function add_def(def)
        if def and not seen[def.name] then
            seen[def.name] = true
            table.insert(results, def)
        end
    end

    local pumps = prototypes.get_entity_filtered { { filter = "type", type = "offshore-pump" } }
    local has_unfiltered_pump = false
    for _, pump in pairs(pumps) do
        if show_hidden or not pump.hidden then
            local filter = get_pump_fluid_filter(pump)
            if filter then
                add_def(build_offshore_pump_def(filter.name))
            else
                has_unfiltered_pump = true
            end
        end
    end
    if has_unfiltered_pump then
        add_def(build_offshore_pump_def("water"))
    end

    local resources = prototypes.get_entity_filtered { { filter = "type", type = "resource" } }
    for _, resource in pairs(resources) do
        if show_hidden or not resource.hidden then
            add_def(build_resource_def(resource))
        end
    end

    local plants = prototypes.get_entity_filtered { { filter = "type", type = "plant" } }
    for _, plant in pairs(plants) do
        if show_hidden or not plant.hidden then
            add_def(build_agriculture_def(plant))
        end
    end

    for item_name, item in pairs(prototypes.item) do
        if (show_hidden or not item.hidden) and item.spoil_result then
            add_def(build_spoilage_def(item_name))
        end
    end

    return results
end

return virtual_recipes
