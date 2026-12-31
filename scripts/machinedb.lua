local commons = require("scripts.commons")
local tools = require("scripts.tools")
local translations = require("scripts.translations")
local gutils = require("scripts.gutils")
local virtual_recipes = require("scripts.virtual_recipes")

---@class MachineInfo
---@field name string
---@field categories {[string]:boolean}
---@field allowed_effects {[string]:boolean}
---@field module_inventory_size integer
---@field crafting_speed number
---@field ingredient_count  number
---@field max_item_product_count number
---@field fluid_input number
---@field fluid_output number

---@class ModuleInfo
---@field name string
---@field effects Effect
---@field category string

---@class MachineDb
---@field machines {[string]:MachineInfo}
---@field category_to_machines {[string]:MachineInfo[]}
---@field modules {[string]:ModuleInfo}
---@field initialized boolean
machinedb = {

    machines = {},
    category_to_machines = {},
    modules = {}

}

---@type {[string]:MachineInfo[]}
local category_to_machines


---@param machine LuaEntityPrototype
---@return MachineInfo
function machinedb.get_machine(machine)
    ---@type MachineInfo
    local existing = machinedb.machines[machine.name]
    if existing then
        return existing
    end

    local fluid_input = 0
    local fluid_output = 0
    if machine.fluidbox_prototypes then
        for _, fb in pairs(machine.fluidbox_prototypes) do
            if fb.production_type == "input" then
                fluid_input = fluid_input + 1
            elseif fb.production_type == "output" then
                fluid_output = fluid_output + 1
            elseif fb.production_type == "input-output" then
                fluid_input = fluid_input + 1
                fluid_output = fluid_output + 1
            end
        end
    end
    local speed = 1
    if machine.type == "offshore-pump" then
        speed = machine.get_pumping_speed("normal") * 60
    elseif machine.type == "mining-drill" then
        speed = machine.mining_speed or 1
    elseif machine.type == "agricultural-tower" then
        speed = 47
    elseif machine.get_crafting_speed then
        speed = machine.get_crafting_speed("normal")
    end
    existing = {
        name = machine.name,
        categories = {},
        allowed_effects = machine.allowed_effects,
        module_inventory_size = machine.module_inventory_size or 0,
        crafting_speed = speed,
        ingredient_count = machine.ingredient_count or 1000,
        max_item_product_count = machine.max_item_product_count or 1000,
        fluid_input = fluid_input,
        fluid_output = fluid_output
    }
    machinedb.machines[machine.name] = existing
    return existing
end

local excluded_module_groups = {

    ["ee-tools"] = true
}

function machinedb.initialize()
    if machinedb.initialized then
        return
    end
    machinedb.initialized = true
    category_to_machines = machinedb.category_to_machines

    for category_name, _ in pairs(prototypes.recipe_category) do
        local machines = prototypes.get_entity_filtered { { filter = "crafting-category", crafting_category = category_name } }
        local machine_infos = {}
        for _, machine in pairs(machines) do
            if not machine.hidden then
                local info = machinedb.get_machine(machine)
                info.categories[category_name] = true
                table.insert(machine_infos, info)
            end
        end
        machinedb.category_to_machines[category_name] = machine_infos
        table.sort(machine_infos, function(e1, e2) return e1.crafting_speed < e2.crafting_speed end)
    end

    local modules = prototypes.get_item_filtered { { filter = "type", type = "module" } }
    for module_name, module in pairs(modules) do
        if not excluded_module_groups[module.group.name] then
            ---@type ModuleInfo
            local module_info = {
                name = module_name,
                effects = module.module_effects,
                category = module.category
            }
            machinedb.modules[module_name] = module_info
        end
    end
end

---@param force LuaForce
---@param machine_name string
---@return boolean
function machinedb.is_machine_enabled(force, machine_name)
    local entity = prototypes.entity[machine_name]
    if entity.hidden then return false end
    if entity.items_to_place_this and entity.items_to_place_this[1] then
        local item = entity.items_to_place_this[1]
        local item_name = type(item) == "table" and item.name or item
        local machine_recipes = prototypes.get_recipe_filtered {
            { filter = "has-product-item",
                elem_filters = { { filter = "name", name = item_name } } } }
        for _, mr in pairs(machine_recipes) do
            if not mr.hidden and force.recipes[mr.name].enabled then
                return true
            end
        end
    else
        return not entity.hidden
    end
    return false
end

local is_machine_enabled = machinedb.is_machine_enabled

---@param g Graph
---@param recipe_name string
---@param enabled_cache {[string]:boolean}
---@return ProductionConfig?
function machinedb.get_default_config(g, recipe_name, enabled_cache)
    local force = g.player.force --[[@as LuaForce]]
    local recipe = gutils.get_recipe_prototype(recipe_name)
    if not recipe then
        return nil
    end

    machinedb.initialize()
    local machines = {}
    local machine_set = {}
    if type(recipe) == "table" and recipe.virtual_type then
        if recipe.virtual_type == "spoilage" then
            return {
                machine_modules = {},
                beacon_count = 0
            }
        end
        for _, entity in pairs(virtual_recipes.get_machines_for_def(recipe)) do
            local info = machinedb.get_machine(entity)
            if not machine_set[info.name] then
                machine_set[info.name] = true
                table.insert(machines, info)
            end
        end
    else
        for _, category in pairs(recipe.categories) do
            local machines_2 = category_to_machines[category]
            if machines_2 then
                for _, m_machine in pairs(machines_2) do
                    if not machine_set[m_machine.name] then
                        machine_set[m_machine.name] = true
                        table.insert(machines, m_machine)
                    end
                end
            end
        end
    end

    local had_machines = machines and table_size(machines) > 0
    machines = gutils.filter_machines_by_surface(g.player, machines)

    local preferred_machines       = g.preferred_machines
    local preferred_modules        = g.preferred_modules
    local preferred_beacon_modules = g.preferred_beacon_modules

    if not machines or table_size(machines) == 0 then
        if had_machines then
            return nil, commons.production_failures.no_machine_on_surface
        end
        return nil
    end

    local inv
    if g.use_machine_in_inventory then
        inv = gutils.get_player_inventory(g.player)
    end

    if not preferred_machines then
        preferred_machines = {}
    end
    if not preferred_modules then
        preferred_modules = {}
    end
    if not preferred_beacon_modules then
        preferred_beacon_modules = {}
    end

    ---@type {[string]:integer}
    local machine_set = {}
    local machine_ids = {}
    local order = 0
    for _, machine_id in pairs(preferred_machines) do
        local signal = tools.id_to_signal(machine_id)
        ---@cast signal -nil
        if not machine_set[signal.name] then
            machine_set[signal.name] = order
            machine_ids[signal.name] = machine_id
            order = order + 1
        end
    end

    local found_index
    local found_order
    local found_in_inventory
    for i = 1, #machines do
        local machine = machines[i]
        local machine_name = machine.name
        local enabled = enabled_cache[machine_name]
        if enabled == nil then
            enabled = is_machine_enabled(force, machine_name)
            enabled_cache[machine_name] = enabled
        end
        if enabled or machine_set[machine_name] then
            local new_order = machine_set[machine_name]
            local new_in_inventory = 0
            if new_order then
                if not found_order or (found_order and new_order < found_order) then
                    found_order = new_order
                    found_index = i
                end
            elseif not found_order then
                if inv then
                    new_in_inventory = inv.get_item_count(machine_name)
                    if new_in_inventory > 0 then
                        found_index = i
                        found_in_inventory = true
                    elseif not found_in_inventory then
                        found_index = i
                    end
                else
                    found_index = i
                end
            end
        end
    end
    if not found_index then
        for i = 1, #machines do
            if machine_set[machines[i].name] then
                found_index = i
                break
            end
        end
        if not found_index then
            found_index = #machines
        end
    end
    local found_machine = machines[found_index]
    local found_machine_name
    if found_machine then
        found_machine_name = machine_ids[found_machine.name]
        if not found_machine_name then
            found_machine_name = found_machine.name
        end
    end

    local found_machine_module

    local preferred_beacon_id = g.preferred_beacon
    local preferred_beacon
    local found_beacon_module
    if preferred_beacon_id then
        local signal = tools.id_to_signal(preferred_beacon_id)
        ---@cast signal -nil
        preferred_beacon = prototypes.entity[signal.name]
    end

    local recipe_allowed_effects = recipe.allowed_effects
    local allowed_module_categories = recipe.allowed_module_categories
    local allowed_module_categories2
    if found_machine then
        allowed_module_categories2 = prototypes.entity[found_machine.name].allowed_module_categories
    end

    for _, module_id in pairs(preferred_modules) do
        local msignal = tools.id_to_signal(module_id)
        ---@cast msignal -nil
        local module = machinedb.modules[msignal.name]

        if not module then
            goto skip
        end

        local effects = module.effects

        if recipe_allowed_effects then
            for name, value in pairs(effects) do
                if not recipe_allowed_effects[name] then
                    if name ~= "quality" or value > 0 then
                        goto skip
                    end
                end
            end
        end
        if allowed_module_categories and not allowed_module_categories[module.category] then
            goto skip
        end
        if allowed_module_categories2 and not allowed_module_categories2[module.category] then
            goto skip
        end

        local allowed_effects = found_machine.allowed_effects
        if not allowed_effects then goto skip end
        if effects.productivity and not allowed_effects.productivity then goto skip end
        if effects.speed and not allowed_effects.speed then goto skip end
        if effects.consumption and not allowed_effects.consumption then goto skip end

        found_machine_module = module_id
        break
        ::skip::
    end


    if preferred_beacon then
        for _, module_id in pairs(preferred_beacon_modules) do
            local bsignal = tools.id_to_signal(module_id)
            ---@cast bsignal -nil
            local module = machinedb.modules[bsignal.name]
            local effects = module.effects

            if recipe_allowed_effects then
                for name, value in pairs(effects) do
                    if not recipe_allowed_effects[name] then
                        if name ~= "quality" or value > 0 then
                            goto skip
                        end
                    end
                end
            end
            if allowed_module_categories and not allowed_module_categories[module.category] then
                goto skip
            end
            if allowed_module_categories2 and not allowed_module_categories2[module.category] then
                goto skip
            end

            local allowed_effects = found_machine.allowed_effects
            if not allowed_effects then goto skip end
            if effects.productivity and not allowed_effects.productivity then goto skip end
            if effects.speed and not allowed_effects.speed then goto skip end
            if effects.consumption and not allowed_effects.consumption then goto skip end


            allowed_effects = preferred_beacon.allowed_effects
            ---@cast allowed_effects -nil
            if effects.productivity and not allowed_effects.productivity then goto skip end
            if effects.speed and not allowed_effects.speed then goto skip end
            if effects.consumption and not allowed_effects.consumption then goto skip end

            found_beacon_module = module_id
            break

            ::skip::
        end
    end

    if not found_machine then
        return nil
    end

    ---@type ProductionConfig
    local config = {
        machine_name = found_machine_name,
    }
    if found_machine_module then
        config.machine_modules = {}
        for i = 1, found_machine.module_inventory_size do
            table.insert(config.machine_modules, found_machine_module)
        end
    end
    if found_beacon_module then
        config.beacon_name = preferred_beacon_id
        config.beacon_modules = {}
        for i = 1, preferred_beacon.module_inventory_size do
            table.insert(config.beacon_modules, found_beacon_module)
        end
    end
    config.beacon_count = g.preferred_beacon_count or 0
    config.recipe_quality = g.default_recipe_quality
    return config
end

---@param g Graph
function machinedb.compute_recipes_productivities(g)
    local techs = g.player.force.technologies
    local productivities = {}
    for name, force_tech in pairs(techs) do
        local tech = prototypes.technology[name]
        if force_tech.researched or (force_tech.level > tech.level) then
            for _, effect in pairs(tech.effects) do
                if effect.type == "change-recipe-productivity" then
                    local recipe = effect.recipe
                    local change = effect.change
                    local productivity = productivities[recipe] or 0
                    local max_level = force_tech.level
                    for level = 1, max_level do
                        productivity = productivity + change
                    end
                    if productivity > 0 then
                        productivities[recipe] = productivity
                    end
                end
            end
        end
    end
    return productivities
end

---@param recipe_name string
---@return MachineInfo[]
function machinedb.get_machines_for_recipe(recipe_name)
    local recipe = gutils.get_recipe_prototype(recipe_name)
    if not recipe then return {} end

    if not machinedb.initialized then
        machinedb.initialize()
    end

    local ingredient_count = #recipe.ingredients
    local product_count = 0

    local fluid_input = 0
    for _, i in pairs(recipe.ingredients) do
        if i.type == "fluid" then
            fluid_input = fluid_input + 1
        end
    end

    local fluid_output = 0
    for _, p in pairs(recipe.products) do
        if p.type == "item" then
            product_count = product_count + 1
        else
            fluid_output = fluid_output + 1
        end
    end

    ---@type MachineInfo[]
    local machines = {}

    ---@param m MachineInfo
    local function add_machine(m)
        if ingredient_count <= m.ingredient_count
            and product_count <= m.max_item_product_count
            and fluid_input <= m.fluid_input
            and fluid_output <= m.fluid_output
        then
            table.insert(machines, m);
        end
    end

    if type(recipe) == "table" and recipe.virtual_type then
        local entities = virtual_recipes.get_machines_for_def(recipe)
        for _, entity in pairs(entities) do
            add_machine(machinedb.get_machine(entity))
        end
    elseif recipe.categories and #recipe.categories > 0 then
        for _, acategory in pairs(recipe.categories) do
            local amachines = machinedb.category_to_machines[acategory]
            if amachines then
                for _, amachine in pairs(amachines) do
                    add_machine(amachine)
                end
            end
        end
    end

    return machines
end

return machinedb
