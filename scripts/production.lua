local commons = require("scripts.commons")
local tools = require("scripts.tools")
local translations = require("scripts.translations")
local gutils = require("scripts.gutils")

local machinedb = require("scripts.machinedb")
local graph = require("scripts.graph")

local production = {}

local abs = math.abs
local math_precision = commons.math_precision

--- Get product amount for one machine
---@param machine ProductionMachine
---@param p Product
---@return number
local function get_base_product_amount(machine, p)
    local shared_probability = (p.shared_probability and (p.shared_probability.max - p.shared_probability.min)) or 1
    local probability = (p.independent_probability or 1) * shared_probability
    local amount = p.amount or ((p.amount_max >= p.amount_min and (p.amount_max + p.amount_min) / 2 or p.amount_min))
    local expected_per_craft = (amount + (p.extra_count_fraction or 0)) * probability

    local ignored = p.ignored_by_productivity or 0
    local productive_amount = math.max(0, expected_per_craft - ignored)

    return machine.theorical_craft_s * (expected_per_craft + productive_amount * machine.productivity)
end

local function get_product_amount(machine, p)
    local total = get_base_product_amount(machine, p)

    if p.type == "item" and machine.grecipe then
        if machine.grecipe.quality_percent then
            total = total * machine.grecipe.quality_percent
        elseif machine.grecipe.recipe_quality and machine.grecipe.recipe_quality ~= "normal" then
            if machine.quality and machine.quality > 0 then
                total = total * machine.quality
            end
        elseif machine.quality and machine.quality > 0 then
            total = total * math.max(0, 1 - machine.quality)
        end
    end

    return total
end

--- Get ingredient amount for one machine
---@param machine ProductionMachine
---@param ingredient Ingredient
---@return number
local function get_ingredient_amount(machine, ingredient)
    local amount = ingredient.amount * machine.limited_craft_s
    return amount
end

---@param machine ProductionMachine
---@return number
local function get_energy(machine)
    if not machine or not machine.machine then return 0 end
    local percent = machine.consumption
    if percent < -0.8 then
        percent = -0.8
    end
    local energy = machine.machine.get_max_energy_usage() * machine.count * (1 + percent) * 60
    return energy
end

---@param burner LuaBurnerPrototype
---@param preferred_fuels string[]?
---@return string?
local function get_preferred_fuel(burner, preferred_fuels)
    local burner_categories = burner.fuel_categories
    if not burner_categories or not preferred_fuels then
        return nil
    end
    for _, fuel_name in ipairs(preferred_fuels) do
        local item = prototypes.item[fuel_name]
        if item and item.fuel_categories then
            for _, category in ipairs(item.fuel_categories) do
                if burner_categories[category] then
                    return fuel_name
                end
            end
        end
    end
    return nil
end

---@param machine ProductionMachine
---@param g Graph?
---@return string?
local function get_energy_key(machine, g)
    local proto = machine and machine.machine
    if not proto then return nil end

    if proto.electric_energy_source_prototype then
        return "electric"
    elseif proto.burner_prototype then
        local burner = proto.burner_prototype
        local preferred_fuel = get_preferred_fuel(burner, g and g.preferred_fuels)
        if preferred_fuel then
            return "item/" .. preferred_fuel
        end
        local categories = {}
        if burner.fuel_categories then
            for category, _ in pairs(burner.fuel_categories) do
                table.insert(categories, category)
            end
        end
        if #categories > 0 then
            table.sort(categories)
            return "burner/" .. table.concat(categories, ",")
        end
        return "burner"
    elseif proto.fluid_energy_source_prototype then
        local fluid_source = proto.fluid_energy_source_prototype
        local filter = fluid_source.fluid_box and fluid_source.fluid_box.filter
        if filter then
            return "fluid/" .. filter.name
        end
        return "fluid"
    elseif proto.heat_energy_source_prototype then
        return "heat"
    elseif proto.void_energy_source_prototype then
        return "void"
    end
    return nil
end

---@param machine ProductionMachine
---@param energy number
---@param energy_key string
---@return number?
local function get_energy_usage_per_s(machine, energy, energy_key)
    local proto = machine and machine.machine
    if not proto or energy <= 0 then return nil end

    local item_name = string.match(energy_key, "^item/(.+)$")
    if item_name and proto.burner_prototype then
        local item_proto = prototypes.item[item_name]
        if item_proto and item_proto.fuel_value and item_proto.fuel_value > 0 then
            local effectivity = proto.burner_prototype.effectivity or 1
            if effectivity > 0 then
                return energy / (item_proto.fuel_value * effectivity)
            end
        end
        return nil
    end

    local fluid_name = string.match(energy_key, "^fluid/(.+)$")
    if fluid_name and proto.fluid_energy_source_prototype then
        local fluid_source = proto.fluid_energy_source_prototype
        local fluid_proto = prototypes.fluid[fluid_name]
        if not fluid_proto then return nil end

        if fluid_source.burns_fluid then
            if fluid_proto.fuel_value and fluid_proto.fuel_value > 0 then
                return energy / fluid_proto.fuel_value
            end
        else
            local max_temp = fluid_source.maximum_temperature
            local default_temp = fluid_proto.default_temperature
            local heat_capacity = fluid_proto.heat_capacity
            if max_temp and default_temp and heat_capacity and max_temp > default_temp and max_temp < math.huge and heat_capacity > 0 then
                return energy / ((max_temp - default_temp) * heat_capacity)
            elseif fluid_source.fluid_usage_per_tick and fluid_source.fluid_usage_per_tick > 0 then
                return fluid_source.fluid_usage_per_tick * machine.count * 60
            end
        end
    end

    return nil
end

---@param module LuaItemPrototype
---@param module_quality string
---@param effectivity number
---@return Effect
function production.get_module_effect(module, module_quality, effectivity)
    local effects = module.module_effects
    local qproto = prototypes.quality[module_quality or "normal"]
    local qmodifier = 1 + qproto.level * 0.3

    local result = {
        speed = 0,
        productivity = 0,
        consumption = 0,
        pollution = 0,
        quality = 0
    }
    if not effects then return result end
    if effects.speed then
        result.speed = effectivity * (effects.speed > 0 and qmodifier * effects.speed or effects.speed)
    end
    if effects.productivity then
        result.productivity = effectivity * qmodifier * effects.productivity
    end
    if effects.consumption then
        result.consumption = effectivity * (effects.consumption < 0 and qmodifier * effects.consumption or effects.consumption)
    end
    if effects.pollution then
        result.pollution = effectivity * (effects.pollution < 0 and qmodifier * effects.pollution or effects.pollution)
    end
    if effects.quality then
        result.quality = effectivity * (effects.quality > 0 and qmodifier * effects.quality or effects.quality)
    end
    return result
end

production.get_product_amount = get_product_amount
production.get_base_product_amount = get_base_product_amount
production.get_ingredient_amount = get_ingredient_amount
production.get_energy = get_energy
production.get_energy_key = get_energy_key


---@param g Graph
---@param grecipe GRecipe
---@param config ProductionConfig
---@return ProductionMachine?
function production.compute_machine(g, grecipe, config)
    local machine = nil

    do
        ---@cast grecipe GRecipe
        if grecipe.is_product then goto skip end

        local recipe_name = grecipe.name
        local recipe = gutils.get_recipe_prototype(recipe_name)

        if grecipe.virtual_type == "spoilage" or not config or not config.machine_name then
            if grecipe.virtual_type == "spoilage" and recipe then
                machine = {
                    name = recipe_name,
                    recipe_name = recipe_name,
                    machine_quality = "normal",
                    grecipe = grecipe,
                    recipe = recipe,
                    config = config or { machine_modules = {}, beacon_count = 0 },
                    modules = {},
                    module_qualities = {},
                    speed = 0,
                    productivity = 0,
                    consumption = 0,
                    pollution = 0,
                    quality = 0,
                    theorical_craft_s = 1 / recipe.energy,
                    limited_craft_s = 1 / recipe.energy,
                    produced_craft_s = 1 / recipe.energy
                }
            end
            goto skip
        end

        local smachine = tools.id_to_signal(config.machine_name)
        local machine_proto = smachine and prototypes.entity[smachine.name]
        if not smachine or not machine_proto then
            machine = {
                grecipe = grecipe,
                recipe = recipe,
                config = config,
                modules = {},
                recipe_quality = gutils.has_item_ingredient(grecipe) and (config.recipe_quality or "normal") or "normal",
                speed = 1,
                productivity = 0,
                consumption = 0,
                pollution = 0,
                quality = 0,
                count = 0,
                produced_craft_s = 1 / recipe.energy
            }
            goto skip
        end

        local m_quality = (smachine.quality and prototypes.quality[smachine.quality]) and smachine.quality or "normal"
        local r_quality = (config.recipe_quality and prototypes.quality[config.recipe_quality]) and config.recipe_quality or "normal"

        ---@type ProductionMachine
        machine = {
            recipe_name = smachine.name,
            machine_quality = m_quality,
            grecipe = grecipe,
            recipe = recipe,
            machine = machine_proto,
            config = config,
            recipe_quality = gutils.has_item_ingredient(grecipe) and r_quality or "normal"
        }

        machine.modules = {}
        machine.module_qualities = {}
        if config.machine_modules then
            for _, module_id in pairs(config.machine_modules) do
                local smodule = tools.id_to_signal(module_id)
                local module_proto = smodule and prototypes.item[smodule.name]
                if module_proto then
                    table.insert(machine.modules, module_proto)
                    local mod_q = (smodule.quality and prototypes.quality[smodule.quality]) and smodule.quality or "normal"
                    table.insert(machine.module_qualities, mod_q)
                end
            end
        end

        local frecipe = g.player.force.recipes[gutils.get_recipe_base_name(recipe_name)]
        local research_productivity = (frecipe and frecipe.productivity_bonus) or 0

        local speed = 0
        ---@cast speed -nil
        local productivity = research_productivity
        local consumption = 0
        local pollution = 0
        local quality = 0

        if machine.machine.effect_receiver then
            local base_effect = machine.machine.effect_receiver.base_effect

            if base_effect then
                productivity = productivity + (base_effect.productivity or 0)
                speed = speed + (base_effect.speed or 0)
                consumption = consumption + (base_effect.consumption or 0)
                quality = quality + (base_effect.quality or 0)
                pollution = pollution + (base_effect.pollution or 0)
            end
        end

        ---@param effects Effect
        ---@param qmodifier number
        ---@param effectivity integer
        local function apply_effect(effects, qmodifier, effectivity)
            if effects then
                if effects.speed then
                    speed = speed + effectivity * (effects.speed > 0 and qmodifier * effects.speed or effects.speed)
                end
                if effects.productivity then
                    productivity = productivity + effectivity * qmodifier * effects.productivity
                end
                if effects.consumption then
                    consumption = consumption + effectivity * (effects.consumption < 0 and qmodifier * effects.consumption or effects.consumption)
                end
                if effects.pollution then
                    pollution = pollution + effectivity * (effects.pollution < 0 and qmodifier * effects.pollution or effects.pollution)
                end
                if effects.quality then
                    quality = quality + effectivity * (effects.quality > 0 and qmodifier * effects.quality or effects.quality)
                end
            end
        end

        if machine.modules then
            for index = 1, #machine.modules do
                local module = machine.modules[index]
                local module_quality = machine.module_qualities[index]
                local effects = module.module_effects
                local qproto = prototypes.quality[module_quality or "normal"]
                local qmodifier = 1 + qproto.level * 0.3

                apply_effect(effects, qmodifier, 1)
            end
        end

        if config.beacon_name and config.beacon_modules and config.beacon_count > 0 then
            local sbeacon = tools.id_to_signal(config.beacon_name)
            local beacon = sbeacon and prototypes.entity[sbeacon.name]
            if beacon then
                local effectivity = beacon.distribution_effectivity
                local profile = beacon.profile
                local beacon_count = config.beacon_count or 0

                local qproto = prototypes.quality[(sbeacon.quality and prototypes.quality[sbeacon.quality]) and sbeacon.quality or "normal"]
                effectivity = effectivity + beacon.distribution_effectivity_bonus_per_quality_level * qproto.level

                if profile then
                    local index = #profile
                    if index > config.beacon_count then
                        index = config.beacon_count
                    end
                    effectivity = profile[index] * effectivity
                end

                for _, module_id in pairs(config.beacon_modules) do
                    local smodule = tools.id_to_signal(module_id)
                    local module = smodule and prototypes.item[smodule.name]
                    if module and module.module_effects then
                        local effects = module.module_effects

                        local mqproto = prototypes.quality[(smodule.quality and prototypes.quality[smodule.quality]) and smodule.quality or "normal"]
                        local qmodifier = 1 + mqproto.level * 0.3

                        apply_effect(effects, qmodifier, effectivity * beacon_count)
                    end
                    ::skip::
                end
            end
        end
        if speed < -0.8 then
            speed = -0.8
        end
        if productivity > 3.0 then
            productivity = 3.0
        end
        machine.name = recipe_name
        machine.speed = speed
        machine.productivity = productivity
        machine.consumption = consumption
        machine.pollution = pollution
        machine.quality = quality / 10

        if machine.machine and recipe then
            if grecipe.virtual_type == "offshore-pump" then
                machine.theorical_craft_s = machine.machine.get_pumping_speed(smachine.quality) * 60
            elseif grecipe.virtual_type == "mining" or grecipe.virtual_type == "pumpjack" then
                productivity = productivity + (g.player.force.mining_drill_productivity_bonus or 0)
                machine.productivity = productivity
                machine.theorical_craft_s = (1 + speed) * (machine.machine.mining_speed or 1) / recipe.energy
            elseif grecipe.virtual_type == "agriculture" then
                -- Agricultural tower manages up to 47 plots in its 7x7 grid around the 3x3 tower
                machine.theorical_craft_s = (1 + speed) * 47 / recipe.energy
            else
                machine.theorical_craft_s = (1 + speed) * machine.machine.get_crafting_speed(smachine.quality) / recipe.energy
            end
            machine.limited_craft_s = machine.theorical_craft_s
            machine.produced_craft_s = machine.limited_craft_s + productivity * machine.theorical_craft_s
        else
            machine.theorical_craft_s = 0
            machine.limited_craft_s = 0
            machine.produced_craft_s = 0
        end
    end
    ::skip::
    return machine
end

local compute_machine = production.compute_machine

---@param g Graph
---@param machines {[string]:ProductionMachine}?
---@param manual_mode boolean?
function production.compute_products(g, machines, manual_mode)
    ---@type table<string, number>
    local product_inputs = {}
    ---@type table<string, number>
    local product_outputs = {}
    ---@type table<string, number>
    local energy_by_category = {}
    ---@type table<string, number>
    local energy_usage_per_s = {}

    g.product_inputs = product_inputs
    g.product_outputs = product_outputs
    g.total_energy = 0
    g.energy_by_category = energy_by_category
    g.energy_usage_per_s = energy_usage_per_s

    if not machines then
        machines = production.get_machines(g)
    end

    --- compute machines
    for _, machine in pairs(machines) do
        local machine_count
        if manual_mode then
            machine_count = machine.grecipe.mcount
        else
            machine_count = machine.count
        end
        if machine_count then
            if machine_count > 0 then
                machine.count = machine_count
                local grecipe = machine.grecipe
                for index, ingredient in pairs(machine.recipe.ingredients) do
                    local iname = grecipe.ingredients[index].name
                    local coef = product_inputs[iname]
                    if not coef then
                        coef = 0
                    end

                    local amount = get_ingredient_amount(machine, ingredient)
                    if abs(amount) >= math_precision then
                        local total = amount * machine_count
                        product_inputs[iname] = coef + total
                    end
                end

                for index, product in pairs(machine.recipe.products) do
                    local prod_name = grecipe.products[index].name
                    local base_q = machine.recipe_quality or g.default_recipe_quality or "normal"
                    if product.type == "item" and not grecipe.quality_percent and ((machine.quality and machine.quality > 0) or base_q ~= "normal") then
                        local base_name = gutils.get_product_base_name(prod_name) or prod_name
                        local base_amount = get_base_product_amount(machine, product)
                        local dist = gutils.get_quality_distribution(g.player and g.player.force, base_q, machine.quality or 0)
                        for _, entry in ipairs(dist) do
                            local pname = (entry.quality == "normal") and base_name or (base_name .. "/=/" .. entry.quality)
                            local amount = base_amount * entry.factor
                            if abs(amount) > math_precision then
                                product_outputs[pname] = (product_outputs[pname] or 0) + amount * machine_count
                            end
                        end
                    else
                        local coef = product_outputs[prod_name] or 0
                        local amount = get_product_amount(machine, product)
                        if abs(amount) <= math_precision then
                            amount = 0
                        else
                            product_outputs[prod_name] = coef + amount * machine_count
                        end
                    end
                end

                if machine.grecipe.visible then
                    local energy = get_energy(machine)
                    g.total_energy = g.total_energy + energy
                    if energy > 0 then
                        local energy_key = get_energy_key(machine, g)
                        if energy_key then
                            energy_by_category[energy_key] = (energy_by_category[energy_key] or 0) + energy
                            local usage_per_s = get_energy_usage_per_s(machine, energy, energy_key)
                            if usage_per_s and usage_per_s > 0 then
                                energy_usage_per_s[energy_key] = (energy_usage_per_s[energy_key] or 0) + usage_per_s
                            end
                        end
                    end
                end
            end
        end
    end
end

---@param g Graph
---@return {[string]:GRecipe}?
function production.compute_recipes(g)
    machinedb.initialize()
    for _, grecipe in pairs(g.recipes) do
        grecipe.machine = nil
        grecipe.computed_config = nil
    end

    local has_neg_value
    if g.iovalues then
        for _, v in pairs(g.iovalues) do
            if type(v) == "number" and v < 0 then
                has_neg_value = true
            end
        end
    else
        return nil
    end

    ---@type {[string]:GRecipe}
    local connected_recipes
    g.use_connected_recipes = false
    if g.always_use_full_selection or has_neg_value then
        connected_recipes = g.selection --[[@as {[string]:GRecipe}]]
    else
        connected_recipes = gutils.get_connected_recipes(g, g.iovalues)
        g.use_connected_recipes = true
    end
    graph.sort_recipes(connected_recipes)

    for _, grecipe in pairs(g.selection) do
        grecipe.machine = nil
    end
    return connected_recipes
end

---@param sorted_list SortedEquation[]
---@param all_recipes {[string]:boolean}
---@param deferred {[string]:boolean}
---@return boolean ok
---@return {[string]:number} machine_counts
---@return string? failed
---@return {[string]:boolean} failed_recipes
local function solve_exact_matrix(sorted_list, all_recipes, deferred)
    local count = #sorted_list
    local equation_list = {}
    local constant_list = {}
    local var_rows = {}
    for i = 1, count do
        local sorted = sorted_list[i]
        local eq = {}
        for k, v in pairs(sorted.eq) do
            eq[k] = v
            local rows = var_rows[k]
            if not rows then
                rows = {}
                var_rows[k] = rows
            end
            rows[i] = true
        end
        equation_list[i] = eq
        constant_list[i] = sorted.constant
    end

    local failed = nil
    local var_list = {}
    local failed_recipes = {}
    local free_recipes = {}
    for k, v in pairs(all_recipes) do
        free_recipes[k] = v
    end

    for i = 1, count do
        ---@type table<string, number>
        local pivot_eq = equation_list[i]

        -- find pivot
        local pivot_var, pivot_value, pivot_deferred
        for var_name, value in pairs(pivot_eq) do
            if value ~= 0 then
                local var_deferred = deferred[var_name]
                if not pivot_value or (not var_deferred and pivot_deferred) then
                    pivot_var = var_name
                    pivot_value = value
                    pivot_deferred = var_deferred
                elseif var_deferred and not pivot_deferred then
                elseif abs(value) > abs(pivot_value) then
                    pivot_var = var_name
                    pivot_value = value
                end
            end
        end
        if not pivot_value then goto next_eq end

        pivot_eq[pivot_var] = 1
        for n, v in pairs(pivot_eq) do
            if n ~= pivot_var then
                pivot_eq[n] = v / pivot_value
            end
        end
        local pivot_cst = constant_list[i] / pivot_value
        constant_list[i] = pivot_cst
        var_list[i] = pivot_var
        free_recipes[pivot_var] = nil

        local p_rows = var_rows[pivot_var]
        if p_rows then
            for j in pairs(p_rows) do
                if j > i then
                    local eq_line = equation_list[j]
                    local pivot_coef = eq_line[pivot_var]
                    if pivot_coef then
                        eq_line[pivot_var] = nil
                        for n, v in pairs(pivot_eq) do
                            if n ~= pivot_var then
                                local old_v = eq_line[n]
                                local nv = (old_v or 0) - pivot_coef * v
                                if abs(nv) > math_precision then
                                    eq_line[n] = nv
                                    if not old_v then
                                        var_rows[n][j] = true
                                    end
                                elseif old_v then
                                    eq_line[n] = nil
                                end
                            end
                        end
                        constant_list[j] = constant_list[j] - pivot_coef * pivot_cst

                        -- check linear depencies
                        if not next(eq_line) and abs(constant_list[j]) > math_precision then
                            failed_recipes[pivot_var] = true
                            failed = commons.production_failures.too_many_constraints
                        end
                    end
                end
            end
        end

        ::next_eq::
    end

    -- Reverse
    for i = count, 1, -1 do
        local pivot_var = var_list[i]
        if pivot_var then
            ---@type table<string, number>
            local pivot_eq = equation_list[i]
            pivot_eq[pivot_var] = nil
            local pivot_cst = constant_list[i]
            local p_rows = var_rows[pivot_var]
            if p_rows then
                if next(pivot_eq) then
                    for j in pairs(p_rows) do
                        if j < i then
                            local eq_line = equation_list[j]
                            local pivot_coef = eq_line[pivot_var]
                            if pivot_coef then
                                eq_line[pivot_var] = nil
                                for n, v in pairs(pivot_eq) do
                                    local nv = (eq_line[n] or 0) - pivot_coef * v
                                    eq_line[n] = abs(nv) > math_precision and nv or nil
                                end
                                constant_list[j] = constant_list[j] - pivot_coef * pivot_cst
                            end
                        end
                    end
                else
                    for j in pairs(p_rows) do
                        if j < i then
                            local eq_line = equation_list[j]
                            local pivot_coef = eq_line[pivot_var]
                            if pivot_coef then
                                eq_line[pivot_var] = nil
                                constant_list[j] = constant_list[j] - pivot_coef * pivot_cst
                            end
                        end
                    end
                end
            end
        end
    end

    -- Compute end values
    ---@type table<string, number>
    local machine_counts = {}
    local main_var = next(free_recipes)

    if main_var and next(free_recipes, main_var) then
        local free_values = {}
        for name, _ in pairs(free_recipes) do
            free_values[name] = 0
        end

        local change = true
        local iter = 1
        while change and iter < 4 do
            change = false
            iter = iter + 1
            for i = count, 1, -1 do
                local eq = equation_list[i]
                local c = constant_list[i]

                local min_free_value, min_eqvalue, min_var_name
                for eqname, eqvalue in pairs(eq) do
                    local free_value = free_values[eqname]
                    if free_value then
                        c = c - free_value * eqvalue
                        if not min_free_value or min_free_value < free_value then
                            min_free_value = free_value
                            min_var_name = eqname
                            min_eqvalue = eqvalue
                        end
                    end
                end
                if min_free_value then
                    local delta = c / min_eqvalue
                    if delta > 0.001 then
                        local newvalue = min_free_value + delta
                        free_values[min_var_name] = newvalue
                        change = true
                    end
                end
            end
        end

        for name, _ in pairs(free_recipes) do
            machine_counts[name] = free_values[name]
        end
    elseif main_var then
        local minv, maxv
        for i = 1, count do
            local eq = equation_list[i]
            local coef = eq[main_var]
            local cst = constant_list[i]

            if coef then
                if abs(coef) < math_precision then
                    if abs(cst) > math_precision then
                        failed = commons.production_failures.linear_dependecy
                        failed_recipes[main_var] = true
                    end
                else
                    local limit = cst / coef
                    if coef >= 0 then
                        if not maxv or limit < maxv then
                            maxv = limit
                        end
                    else
                        if not minv or limit > minv then
                            minv = limit
                        end
                    end
                end
            end
        end

        --- compute end value
        local main_value = 0
        if minv then
            if maxv then
                main_value = math.min(maxv, minv)
                if minv > maxv then
                    failed = commons.production_failures.too_many_constraints
                    failed_recipes[main_var] = true
                end
            else
                main_value = minv
            end
        elseif maxv then
            main_value = maxv
        end
        if not main_value or main_value < 0 then
            failed = commons.production_failures.too_many_constraints
            failed_recipes[main_var] = true
        else
            machine_counts[main_var] = main_value
        end
    end

    if main_var then
        for i = count, 1, -1 do
            local recipe_name = var_list[i]
            if recipe_name then
                local eq = equation_list[i]
                local machine_count = constant_list[i]
                for name, value in pairs(eq) do
                    local mc = machine_counts[name]
                    if mc then
                        machine_count = machine_count - mc * value
                    end
                end
                if abs(machine_count) < math_precision then
                    machine_count = 0
                end
                machine_counts[recipe_name] = machine_count
                if machine_count < 0 then
                    failed = commons.production_failures.too_many_constraints
                    failed_recipes[recipe_name] = true
                end
            end
        end
    else
        for i = count, 1, -1 do
            local recipe_name = var_list[i]
            if recipe_name then
                local machine_count = constant_list[i]
                if abs(machine_count) < math_precision then
                    machine_count = 0
                end
                machine_counts[recipe_name] = machine_count
                if machine_count < 0 then
                    failed = commons.production_failures.too_many_constraints
                    failed_recipes[recipe_name] = true
                end
            end
        end
    end

    return (failed == nil), machine_counts, failed, failed_recipes
end

---@param g Graph
function production.compute_matrix(g)
    local connected_recipes = production.compute_recipes(g)
    if not connected_recipes then
        return
    end

    g.real_manual_mode = g.manual_mode
    gutils.clean_iovalues(g)
    g.relaxed_products = nil

    local failed = nil

    ---@type {[string]:ProductionMachine}
    local machines = {}
    local enabled_cache = {}
    for recipe_name, grecipe in pairs(connected_recipes) do
        ---@cast grecipe GRecipe

        if not grecipe.is_product then
            local config = grecipe.production_config
            local failure_reason
            if not config then
                config, failure_reason = machinedb.get_default_config(g, recipe_name, enabled_cache)
            end
            if config then
                local machine = compute_machine(g, grecipe, config)
                grecipe.machine = machine
                if machine then
                    if not machine.machine and grecipe.virtual_type ~= "spoilage" then
                        g.production_failed = commons.production_failures.cannot_find_machine
                        g.production_recipes_failed = {
                            [recipe_name] = true
                        }
                        return
                    end
                    gutils.sync_recipe_quality_products(g, grecipe, machine)
                    machines[recipe_name] = machine
                end
            else
                failed = failure_reason or commons.production_failures.use_handcraft_recipe
                g.production_failed = failed
                g.production_recipes_failed = { [recipe_name] = true }
                return
            end
        end
    end

    ---@type {[string]:{[string]:number}}       @ prod name => recipe name => number
    local equations = {}

    ---@type table<string, number>
    local iovalues = {}

    ---@type table<string, boolean>
    local is_free = {}
    ---@type table<string, boolean>
    local is_input = {}
    ---@type table<string, boolean>
    local is_output = {}

    if g.iovalues then
        for product_name, iovalue in pairs(g.iovalues) do
            if iovalue == true then
                is_free[product_name] = true
            else
                iovalues[product_name] = iovalue --[[@as number]]
            end
        end
    end

    local all_recipes = {}

    ---@type {[string]:string[]}
    local product_to_recipes = {}

    for _, machine in pairs(machines) do
        local grecipe = machine.grecipe
        local recipe_name = grecipe.name
        local index = 1
        for _, ingredient in pairs(machine.recipe.ingredients) do
            local iname = grecipe.ingredients[index].name
            local eq = equations[iname]
            if not eq then
                eq = {}
                equations[iname] = eq
            end
            is_input[iname] = true
            local coef = eq[recipe_name]
            if not coef then
                coef = 0
            end
            coef = coef - ingredient.amount * machine.limited_craft_s
            eq[recipe_name] = coef
            all_recipes[recipe_name] = true
            index = index + 1
        end

        index = 1
        for _, product in pairs(machine.recipe.products) do
            local base_pname = grecipe.products[index].name
            local function add_output(pname, amount)
                local eq = equations[pname]
                if not eq then
                    eq = {}
                    equations[pname] = eq
                end
                is_output[pname] = true
                eq[recipe_name] = (eq[recipe_name] or 0) + amount
                local products = product_to_recipes[pname]
                if not products then
                    products = { recipe_name }
                    product_to_recipes[pname] = products
                else
                    table.insert(products, recipe_name)
                end
            end

            local base_q = machine.recipe_quality or g.default_recipe_quality or "normal"
            if product.type == "item" and not grecipe.quality_percent and ((machine.quality and machine.quality > 0) or base_q ~= "normal") then
                local base_name = gutils.get_product_base_name(base_pname) or base_pname
                local base_amount = get_base_product_amount(machine, product)
                local dist = gutils.get_quality_distribution(g.player and g.player.force, base_q, machine.quality or 0)
                for _, entry in ipairs(dist) do
                    local pname = (entry.quality == "normal") and base_name or (base_name .. "/=/" .. entry.quality)
                    add_output(pname, base_amount * entry.factor)
                end
            else
                add_output(base_pname, get_product_amount(machine, product))
            end
            all_recipes[recipe_name] = true
            index = index + 1
        end
    end

    local free_recipes

    local to_solve = {}
    local eq_values = {}
    for name, value in pairs(iovalues) do
        eq_values[name] = value
    end

    ---@type {[string]:boolean}
    local bound_products = {}
    for product_name, eq in pairs(equations) do
        if is_input[product_name] and is_output[product_name] then
            if not is_free[product_name] then
                if not iovalues[product_name] then
                    eq_values[product_name] = 0
                end
            end
        end
        if eq_values[product_name] then
            to_solve[product_name] = eq
            bound_products[product_name] = true
        end
    end
    g.bound_products = bound_products

    ---@class SortedEquation
    ---@field eq {[string]:number}
    ---@field constant number
    ---@field product_name string
    ---@field is_output boolean

    local deferred = {}

    ---@type SortedEquation[]
    local sorted_list = {}
    for product_name, eq in pairs(to_solve) do
        local s = {
            eq = eq,
            constant = eq_values[product_name],
            product_name = product_name,
            is_output = (not not iovalues[product_name]) or (is_output[product_name] and not is_input[product_name])
        }
        table.insert(sorted_list, s)
    end

    for product_name, recipes in pairs(product_to_recipes) do
        if is_output[product_name] and not is_input[product_name] then
            for _, recipe_name in pairs(recipes) do
                deferred[recipe_name] = true
            end
        end
    end

    table.sort(sorted_list,
        ---@param s1 SortedEquation
        ---@param s2 SortedEquation
        ---@return boolean
        function(s1, s2)
            local result
            if s1.is_output then
                if s2.is_output then
                    result = s1.product_name < s2.product_name
                else
                    result = false
                end
            elseif s2.is_output then
                result = true
            else
                result = s1.product_name < s2.product_name
            end
            return not result
        end
    )
    local ok, machine_counts, exact_failed, failed_recipes = solve_exact_matrix(sorted_list, all_recipes, deferred)
    failed = exact_failed

    if not ok then
        local function score_counts(counts)
            local active, total, neg_count, neg_sum = 0, 0, 0, 0
            for _, v in pairs(counts) do
                if v > math_precision then
                    active = active + 1
                    total = total + v
                elseif v < -math_precision then
                    neg_count = neg_count + 1
                    neg_sum = neg_sum - v
                end
            end
            return active, total, neg_count, neg_sum
        end

        local function filter_sorted(excluded)
            local filtered = {}
            for _, s in ipairs(sorted_list) do
                if not excluded[s.product_name] then
                    table.insert(filtered, s)
                end
            end
            return filtered
        end

        local relaxed_set = {}
        local best_counts

        -- Try relaxing internal 0-balance products first, then user iovalues if needed
        local candidate_groups = {
            function(s) return not iovalues[s.product_name] end,
            function(s) return not not iovalues[s.product_name] end
        }

        for _, group_pred in ipairs(candidate_groups) do
            if best_counts then break end
            for _ = 1, #sorted_list do
                local best_ok_name, best_ok_counts, best_ok_active, best_ok_total
                local best_step_name, best_step_neg, best_step_neg_sum, best_step_active

                for _, s in ipairs(sorted_list) do
                    if not relaxed_set[s.product_name] and group_pred(s) then
                        relaxed_set[s.product_name] = true
                        local sub = filter_sorted(relaxed_set)
                        local ex_ok, ex_counts = solve_exact_matrix(sub, all_recipes, deferred)
                        local active, total, neg_count, neg_sum = score_counts(ex_counts)

                        if ex_ok then
                            if not best_ok_active or active > best_ok_active or
                                (active == best_ok_active and total > best_ok_total + math_precision) then
                                best_ok_name = s.product_name
                                best_ok_counts = ex_counts
                                best_ok_active = active
                                best_ok_total = total
                            end
                        elseif not best_ok_name then
                            if not best_step_neg or neg_count < best_step_neg or
                                (neg_count == best_step_neg and neg_sum < best_step_neg_sum - math_precision) or
                                (neg_count == best_step_neg and abs(neg_sum - best_step_neg_sum) <= math_precision and active > best_step_active) then
                                best_step_name = s.product_name
                                best_step_neg = neg_count
                                best_step_neg_sum = neg_sum
                                best_step_active = active
                            end
                        end

                        relaxed_set[s.product_name] = nil
                    end
                end

                if best_ok_name then
                    relaxed_set[best_ok_name] = true
                    best_counts = best_ok_counts
                    break
                elseif best_step_name then
                    relaxed_set[best_step_name] = true
                else
                    break
                end
            end
        end

        if best_counts then
            local relaxed_products = {}
            for pname, _ in pairs(relaxed_set) do
                relaxed_products[pname] = true
                bound_products[pname] = nil
            end
            g.relaxed_products = relaxed_products
            machine_counts = best_counts
            failed = nil
            failed_recipes = {}
        end
    end

    local adjust_module = false
    for name, count in pairs(machine_counts) do
        local machine = machines[name]
        if machine then
            if adjust_module and not machine.grecipe.production_config then
                if machine.speed > 1 and machine.quality <= 0 then
                    local module_count = #machine.modules
                    if machine.modules and module_count > 0 then
                        local module = machine.modules[1]
                        local effects = production.get_module_effect(module, machine.module_qualities[1], 1)
                        if effects.speed > 0 and effects.productivity == 0 and effects.quality <= 0 then
                            local excess_module_count = (math.ceil(count) - count) * (1 + machine.speed) / effects.speed
                            if excess_module_count >= 1 then
                                if excess_module_count >= module_count then
                                    excess_module_count = module_count
                                end
                                local computed_config = machinedb.get_default_config(g, machine.grecipe.name, {})
                                if computed_config then
                                    machine.grecipe.computed_config = computed_config
                                    for _ = 1, excess_module_count do
                                        table.remove(computed_config.machine_modules, 1)
                                        table.remove(machine.modules, 1)
                                        table.remove(machine.module_qualities, 1)
                                    end
                                    local new_speed = 1 + machine.speed - excess_module_count * effects.speed
                                    count = count * (machine.speed + 1) / new_speed
                                    machine.speed = new_speed
                                end
                            end
                        end
                    end
                end
            end
            machine.count = count
        end
    end

    local manual_mode = g.manual_mode or failed or not (g.iovalues) or table_size(g.iovalues) == 0
    g.real_manual_mode = manual_mode

    if not g.real_manual_mode then
        --- compute products
        production.compute_products(g, machines, manual_mode)
    else
        if table_size(g.iovalues) ~= 0 then
            production.recompute_manual_all(g)
        end
    end

    g.production_failed = failed
    g.production_recipes_failed = failed_recipes
    return machines
end

---@param g Graph
---@param machines {[string]:ProductionMachine}
function production.compute_linear(g, machines)
    ---@type ProductionMachine[]
    local machine_table = {}
    for _, machine in pairs(machines) do
        table.insert(machine_table, machine)
    end
    table.sort(machine_table,
        ---@param m1 ProductionMachine
        ---@param m2 ProductionMachine
        function(m1, m2)
            return m1.grecipe.sort_level < m2.grecipe.sort_level
        end)

    local requested = {}
    local free = {}
    for name, value in pairs(g.iovalues) do
        if value == true then
            free[name] = true
        else
            requested[name] = value
        end
    end

    for i = #machine_table, 1, -1 do
        local machine = machine_table[i]
        local grecipe = machine.grecipe

        local max_count
        local max_index
        for iproduct, gproduct in pairs(grecipe.products) do
            local vreq = requested[gproduct.name]
            if vreq and vreq > 0 then
                local new_count = vreq / production.get_product_amount(machine, machine.recipe.products[iproduct])
                if not max_count or new_count > max_count then
                    max_count = new_count
                    max_index = iproduct
                end
            end
        end

        if not max_index then
            machine.count = 0
        else
            machine.count = max_count
            for iproduct, gproduct in pairs(grecipe.products) do
                local amount = max_count * production.get_product_amount(machine, machine.recipe.products[iproduct])
                requested[gproduct.name] = (requested[gproduct.name] or 0) - amount
            end
            for index, ingredient in pairs(grecipe.ingredients) do
                local amount = max_count * production.get_ingredient_amount(machine, machine.recipe.ingredients[index])
                requested[ingredient.name] = (requested[ingredient.name] or 0) + amount
            end
        end
    end
end

---@param g Graph
---@param structure_change boolean?
function production.push(g, structure_change)
    if not storage.production_queue then
        storage.production_queue = {}
    end
    local player_index = g.player.index
    local data = storage.production_queue[player_index]
    if data then
        if structure_change then
            data.structure_change = true
        end
    else
        storage.production_queue[player_index] = { g = g, structure_change = structure_change }
    end
end

---@param g Graph
function production.clear(g)
    g.iovalues = {}
    for _, grecipe in pairs(g.recipes) do
        grecipe.machine = nil
    end
    g.product_inputs = nil
    g.product_outputs = nil
    g.energy_by_category = nil
    g.energy_usage_per_s = nil
    g.production_failed = nil
    g.relaxed_products = nil
    gutils.fire_production_data_change(g)
end

---@param g Graph
---@return ProductionMachine[]
function production.get_machines(g)
    ---@type ProductionMachine[]
    local machines = {}
    local manual_mode = g.real_manual_mode
    for _, grecipe in pairs(g.selection) do
        local machine = grecipe.machine
        if manual_mode then
            table.insert(machines, machine)
        else
            if machine and machine.count and machine.count > math_precision then
                table.insert(machines, machine)
            end
        end
    end
    table.sort(machines, function(m1, m2) return m1.grecipe.sort_level < m2.grecipe.sort_level end)
    return machines
end

---@param g Graph
---@param recipe_name string
---@param inputs table<string, number>
local function recompute_manual_recipe(g, recipe_name, inputs)
    local grecipe = g.recipes[recipe_name]
    local selected_machine = grecipe.machine
    if not selected_machine then return end

    local recipe = gutils.get_recipe_prototype(recipe_name)
    if recipe and #recipe.products > 0 then
        local mcount
        for _, p in pairs(recipe.products) do
            local product_id = p.type .. "/" .. p.name
            local input_amount = inputs[product_id] or 0

            if recipe.ingredients then
                for _, i in pairs(recipe.ingredients) do
                    local ingredient_id = i.type .. "/" .. i.name
                    if ingredient_id == product_id then
                        goto next_product
                    end
                end
            end

            if g.iovalues[product_id] == true then
                goto next_product
            end
            local is_target
            if type(g.iovalues[product_id]) == "number" then
                input_amount = input_amount + g.iovalues[product_id]
                is_target = true
            end
            if input_amount and input_amount > 0 then
                local amount_per_machine = production.get_product_amount(selected_machine, p)
                local n = input_amount / amount_per_machine
                if is_target then
                    mcount = n
                    break
                end
                if not mcount or mcount < n then
                    mcount = n
                end
            end
            ::next_product::
        end
        if mcount then
            selected_machine.grecipe.mcount = mcount
            return true
        else
            selected_machine.grecipe.mcount = 0
            return true
        end
    end
end

---@param g Graph
---@param recipe_name? string @if nil recompute all recipes
local function recompute_manual_all(g, recipe_name)
    local machines = production.get_machines(g)
    local found
    local inputs
    if recipe_name then
        for index = 1, #machines do
            local machine = machines[index]
            if machine.grecipe.name == recipe_name then
                found = index
                break
            end
        end

        local tail = {}
        for index = found + 1, #machines do
            table.insert(tail, machines[index])
        end
        production.compute_products(g, tail, true)
        inputs = g.product_inputs
    else
        found = #machines
        inputs = {}
    end

    for index = found, 1, -1 do
        local machine = machines[index]
        local recipe_name = machine.grecipe.name
        if recompute_manual_recipe(g, recipe_name, inputs) then
            production.compute_products(g, { machine }, true)
            for name, count in pairs(g.product_inputs) do
                inputs[name] = (inputs[name] or 0) + count
            end
            for name, count in pairs(g.product_outputs) do
                inputs[name] = (inputs[name] or 0) - count
            end
        end
    end
    production.compute_products(g, machines, true)
end

production.recompute_manual_all = recompute_manual_all

tools.on_nth_tick(30, function()
    local production_queue = storage.production_queue
    if not production_queue then
        return
    end
    storage.production_queue = nil
    for _, data in pairs(production_queue) do
        production.compute_matrix(data.g)
        tools.fire_user_event(commons.production_compute_event, { g = data.g, structure_change = data.structure_change })
    end
end)

tools.register_user_event(commons.selection_change_event, function(data)
    production.push(data.g, true)
end)

tools.register_user_event(commons.production_data_change_event, function(data)
    production.push(data.g)
end)

return production
