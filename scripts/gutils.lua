local commons = require("scripts.commons")
local tools = require("scripts.tools")
local translations = require("scripts.translations")
local virtual_recipes = require("scripts.virtual_recipes")

local gutils = {}

local recipe_entity_names = commons.recipe_entity_names

local function np(name)
    return commons.prefix .. "-gutils." .. name
end

---@param ids LuaRenderObject[]?
---@return nil
function gutils.destroy_drawing(ids)
    if not ids then return nil end

    for _, id in pairs(ids) do
        id.destroy()
    end
    return nil
end

---@param grecipe GRecipe
---@return {[string]:GProduct}
function gutils.product_set(grecipe)
    local result = {}
    for _, gproduct in pairs(grecipe.ingredients) do
        result[gproduct.name] = gproduct
    end
    for _, gproduct in pairs(grecipe.products) do
        result[gproduct.name] = gproduct
    end
    return result
end

---@param player LuaPlayer
---@return Graph
function gutils.get_graph(player)
    return tools.get_vars(player).graph
end

local match = string.match

---@param player LuaPlayer
---@param grecipe GRecipe
---@return LocalisedString
function gutils.get_recipe_name(player, grecipe)
    ---@type LocalisedString
    local localised_name

    if grecipe.virtual_type then
        return virtual_recipes.get_localised_name(player, grecipe)
    elseif grecipe.is_product then
        local type, name, arg = string.gmatch(grecipe.name, "([^/]+)/([^/]+)(.*)")()
        if type == "item" then
            localised_name = translations.get_item_name(player.index, name)
        else -- fluid
            localised_name = translations.get_fluid_name(player.index, name)
            if (arg ~= "") then
                local temperature = string.sub(arg, 2)
                localised_name = { "", localised_name, { np("temperature"), temperature } }
            end
        end
    else
        localised_name = translations.get_recipe_name(player.index, grecipe.name) or ""
    end
    return localised_name
end

---@param player LuaPlayer
---@param name string
---@return LocalisedString
function gutils.get_product_name(player, name)
    ---@type LocalisedString
    local localised_name

    local type, lname, rest = string.gmatch(name, "([^/]+)/([^/]+)(.*)")()
    if type == "item" then
        localised_name = translations.get_item_name(player.index, lname)
        if rest and string.sub(rest, 1, 3) == "/=/" then
            local qname = string.sub(rest, 4)
            if qname ~= "" and qname ~= "normal" then
                localised_name = (localised_name or lname) .. " (" .. qname .. ")"
            end
        end
    else -- fluid
        localised_name = translations.get_fluid_name(player.index, lname)
    end
    return localised_name
end

---@param g Graph
---@param line integer
---@param col integer
---@return number
---@return number
function gutils.get_position(g, col, line)
    local grid_size = g.grid_size
    local x = col * grid_size + 0.5
    local y = line * grid_size + 0.5
    return x, y
end

---@param g Graph
---@param x number
---@param y number
---@return number
---@return number
function gutils.get_colline(g, x, y)
    local grid_size = g.grid_size
    local col = math.floor((x - 0.5 + grid_size / 2) / grid_size)
    local line = math.floor((y - 0.5 + grid_size / 2) / grid_size)
    return col, line
end

---@param g Graph
---@param recipe GRecipe
---@return MapPosition?
function gutils.get_recipe_position(g, recipe)
    if not recipe.col then return nil end
    local x, y = gutils.get_position(g, recipe.col, recipe.line)
    return { x = x, y = y }
end

---@param player LuaPlayer
---@param position MapPosition
function gutils.move_view(player, position)
    local speed = 50 / 60.0
    local origin = player.position
    local dx = (position.x - origin.x)
    local dy = (position.y - origin.y)
    local dist = math.sqrt(dx * dx + dy * dy)
    local count = math.ceil(dist / speed)
    if count == 0 then return end
    dx = dx / count
    dy = dy / count
    if not storage.recipe_move then
        storage.recipe_move = {}
    end
    storage.recipe_move[player.index] = {
        x = origin.x,
        y = origin.y,
        dx = dx,
        dy = dy,
        count = count
    }
end

---@param player LuaPlayer
---@param recipe_name string
---@param fast boolean?
function gutils.move_to_recipe(player, recipe_name, fast)
    local g = gutils.get_graph(player)
    if not g then return end

    if g.surface ~= player.surface then return end

    local grecipe = g.recipes[recipe_name]
    if not grecipe or not grecipe.line then return end

    local position = gutils.get_recipe_position(g, grecipe)
    if not position then return end

    if fast then
        player.set_controller { type = defines.controllers.remote, position = position, surface = g.surface }
    else
        gutils.move_view(player, position)
    end
end

---@class MoveProcess
---@field dx number
---@field dy number
---@field count integer

local function move_tick_handler()
    ---@type {[integer]:MoveProcess}
    local moves = storage.recipe_move
    if not moves then return end

    local toremove = {}
    for player_index, move in pairs(moves) do
        local player = game.players[player_index]
        local g = gutils.get_graph(player)
        local count = move.count
        count = count - 1
        if count <= 0 then
            toremove[player_index] = true
        else
            local pos = player.position
            local x = pos.x + move.dx
            local y = pos.y + move.dy
            gutils.teleport(player, { x, y })
            move.count = count
        end
    end
    for player_index, _ in pairs(toremove) do
        moves[player_index] = nil
    end
    if table_size(moves) == 0 then
        storage.recipe_move = nil
    end
end
tools.on_event(defines.events.on_tick, move_tick_handler)

---@param g Graph
---@param recipe GRecipe?
---@return boolean
function gutils.select_current_recipe(g, recipe)
    if not recipe then return false end
    if g.selection[recipe.name] then return false end
    g.selection[recipe.name] = recipe
    if g.visibility == commons.visibility_layers then
        recipe.layer = g.current_layer
    end
    return true
end

---@param g Graph
---@param keep_position boolean?
---@return boolean
function gutils.compute_visibility(g, keep_position)
    local show_only_researched = g.show_only_researched
    local position_missing = false
    if g.visibility == commons.visibility_selection then
        local selection = g.selection
        if not selection then
            selection = {}
        end
        for _, grecipe in pairs(g.recipes) do
            grecipe.selector_positions = nil
            grecipe.entity = nil
            grecipe.visible = true
            if selection[grecipe.name] then
                if not keep_position then
                    grecipe.line = nil
                    grecipe.col = nil
                elseif not grecipe.line or not grecipe.col then
                    position_missing = true
                end
            else
                grecipe.line = nil
                grecipe.col = nil
                grecipe.visible = nil
            end
        end
    elseif g.visibility == commons.visibility_layers then
        local selection = g.selection
        if not selection then
            selection = {}
        end
        local visible_layers = g.visible_layers
        if not visible_layers then
            visible_layers = {}
        end
        for _, grecipe in pairs(g.recipes) do
            grecipe.selector_positions = nil
            grecipe.entity = nil
            if selection[grecipe.name] then
                if grecipe.layer and visible_layers[grecipe.layer] then
                    grecipe.visible = true
                else
                    grecipe.visible = nil
                end
                if not keep_position then
                    grecipe.line = nil
                    grecipe.col = nil
                else
                    if not grecipe.line or not grecipe.col then
                        position_missing = true
                    end
                end
            else
                grecipe.line = nil
                grecipe.col = nil
                grecipe.visible = nil
            end
        end
    else -- if g.visibility == commons.visibility_all then
        for _, grecipe in pairs(g.recipes) do
            if not keep_position then
                grecipe.line = nil
                grecipe.col = nil
            end
            grecipe.visible = true
            grecipe.entity = nil
            grecipe.selector_positions = nil
            if not g.show_hidden and grecipe.hidden then
                grecipe.visible = false
            end
            if show_only_researched and not grecipe.enabled then
                grecipe.visible = false
            end
        end
    end
    return position_missing
end

---@param g Graph
---@return table<string, GProduct>
function gutils.get_visible_products(g)
    local products = {}
    for _, product in pairs(g.products) do
        for _, grecipe in pairs(product.ingredient_of) do
            if grecipe.visible then
                products[product.name] = product
                goto skip
            end
        end
        for _, grecipe in pairs(product.product_of) do
            if grecipe.visible then
                products[product.name] = product
                goto skip
            end
        end
        ::skip::
    end
    return products
end

---@generic KEY
---@param recipes table<KEY, GRecipe>
---@return table<KEY, GRecipe>
function gutils.filter_enabled_recipe(recipes)
    local new_recipes = {}
    for key, recipe in pairs(recipes) do
        if recipe.enabled and not recipe.is_product then
            new_recipes[key] = recipe
        end
    end
    return new_recipes
end

---@generic KEY
---@param recipes table<KEY, GRecipe>
---@return table<KEY, GRecipe>
function gutils.filter_non_product_recipe(recipes)
    local new_recipes = {}
    for key, recipe in pairs(recipes) do
        if not recipe.is_product then
            new_recipes[key] = recipe
        end
    end
    return new_recipes
end

---@generic KEY
---@param recipes table<KEY, GRecipe>
---@param g Graph
---@return table<KEY, GRecipe>
function gutils.filter_candidate_recipes(recipes, g)
    local lab_packs = g.lab_packs
    if lab_packs == nil or #lab_packs == 0 then
        local new_recipes = {}
        for _, recipe in pairs(recipes) do
            if not recipe.derived_from then table.insert(new_recipes, recipe) end
        end
        return new_recipes
    end

    local lab_filter = {}
    for _, lab in pairs(lab_packs) do
        lab_filter[lab] = true
    end
    local new_recipes = {}
    for _, recipe in pairs(recipes) do
        if recipe.derived_from then goto skip end
        if recipe.virtual_type then
            new_recipes[recipe.name] = recipe
            goto skip
        end
        local base_name = gutils.get_recipe_base_name(recipe.name)
        if not prototypes.recipe[base_name] then goto skip end
        local technologies = prototypes.get_technology_filtered({ { filter = "unlocks-recipe", recipe = base_name } })
        if #technologies > 0 then
            for _, tech in pairs(technologies) do
                for _, ingredient in pairs(tech.research_unit_ingredients) do
                    if not lab_filter[ingredient.name] then
                        goto skip
                    end
                end
            end
        else
            local frecipe = g.player.force.recipes[base_name]
            if not frecipe or not frecipe.enabled then
                goto skip
            end
        end
        new_recipes[recipe.name] = recipe
        ::skip::
    end
    return new_recipes
end

---@param grecipe GRecipe
function gutils.get_connected_recipe(grecipe)
    local result = gutils.get_connected_ingredients(grecipe)
    gutils.get_connected_productions(grecipe)
    result[grecipe.name] = nil
    return result
end

---@param grecipe GRecipe
---@param result table<string, GRecipe>?
---@return table<string, GRecipe>
function gutils.get_connected_ingredients(grecipe, result)
    if not result then result = {} end

    for _, ingredient in pairs(grecipe.ingredients) do
        for _, irecipe in pairs(ingredient.product_of) do
            if irecipe.visible then
                result[irecipe.name] = irecipe
            end
        end
    end
    return result
end

---@param grecipe GRecipe
---@param result table<string, GRecipe>?
---@return table<string, GRecipe>
function gutils.get_connected_productions(grecipe, result)
    if not result then result = {} end

    for _, product in pairs(grecipe.products) do
        for _, precipe in pairs(product.ingredient_of) do
            if precipe.visible and precipe.col then
                result[precipe.name] = precipe
            end
        end
    end
    return result
end

---@param g Graph
---@param recipes {[string]:GRecipe}?
---@return table<string, GProduct>
---@return table<string, GProduct>
---@return table<string, GProduct>
---@return table<string, GProduct>
---@return table<string, GRecipe>
function gutils.get_product_flow(g, recipes)
    ---@type table<string, GProduct>
    local inputs
    ---@type table<string, GProduct>
    local outputs
    ---@type table<string, GProduct>
    local intermediates
    ---@type table<string, GProduct>
    local all

    inputs = {}
    outputs = {}
    intermediates = {}
    all = {}
    local used_recipes = {}
    if recipes then
        for _, recipe in pairs(recipes) do
            if recipe.visible and not recipe.is_product then
                used_recipes[recipe.name] = recipe
                for _, ingredient in pairs(recipe.ingredients) do
                    local name = ingredient.name
                    inputs[name] = ingredient
                    all[name] = ingredient
                end
            end
        end
        for _, recipe in pairs(recipes) do
            if recipe.visible and not recipe.is_product then
                used_recipes[recipe.name] = recipe
                for _, product in pairs(recipe.products) do
                    local name = product.name
                    if inputs[name] then
                        intermediates[name] = product
                        inputs[name] = nil
                    elseif not intermediates[name] then
                        outputs[name] = product
                    end
                    all[name] = product
                end
            end
        end
    end
    return inputs, outputs, intermediates, all, used_recipes
end

local line_margin = 5

---@param flow LuaGuiElement
---@param title LocalisedString?
function gutils.add_line(flow, title)
    if not title then
        line = flow.add { type = "line" }
        line.style.top_margin = line_margin
        line.style.bottom_margin = line_margin
    else
        local hflow = flow.add { type = "flow", direction = "horizontal" }
        hflow.add { type = "label", caption = title }
        local line = hflow.add { type = "line" }
        line.style.top_margin = 10
        hflow.style.top_margin = 3
        hflow.style.bottom_margin = 5
    end
end

---@param g Graph
function gutils.fire_selection_change(g)
    tools.fire_user_event(commons.selection_change_event, { g = g })
end

---@param g Graph
function gutils.recenter(g)
    local mincol, maxcol, minline, maxline

    local count = 0
    for _, grecipe in pairs(g.recipes) do
        if grecipe.col then
            if minline then
                if grecipe.col < mincol then mincol = grecipe.col end
                if grecipe.col > maxcol then maxcol = grecipe.col end
                if grecipe.line < minline then minline = grecipe.line end
                if grecipe.line > maxline then maxline = grecipe.line end
            else
                mincol, minline = grecipe.col, grecipe.line
                maxcol, maxline = grecipe.col, grecipe.line
            end
        end
    end

    local center_col = 0
    local center_line = 0
    if minline then
        center_col = math.floor((mincol + maxcol) / 2)
        center_line = math.floor((minline + maxline) / 2)
    end

    local x, y = gutils.get_position(g, center_col, center_line)

    gutils.teleport(g.player, { x, y })
end

---@param recipes table<any, GRecipe>
---@param gname string?
function gutils.compute_sum(recipes, gname)
    local col, line, count = 0, 0, 0
    for _, recipe in pairs(recipes) do
        if recipe.visible and recipe.col and recipe.name ~= gname then
            col = col + recipe.col
            line = line + recipe.line
            count = count + 1
        end
    end
    return col, line, count
end

---@param container LuaGuiElement
---@param product_name string
---@param button_name string?
---@return LuaGuiElement
---@return string
---@return string
---@return string?
function gutils.create_product_button(container, product_name, button_name)
    ---@cast button_name -nil
    local b
    local type, name, rest = string.gmatch(product_name, "([^/]+)/([^/]+)(.*)")()
    local temperature
    local quality
    if rest and rest ~= "" then
        if string.sub(rest, 1, 3) == "/=/" then
            quality = string.match(rest, "/=/([^/]+)$")
        else
            temperature = string.sub(rest, 2)
        end
    end
    if type == "item" then
        if quality and quality ~= "normal" then
            b = container.add { type = "choose-elem-button", elem_type = "item-with-quality", name = button_name }
            b.elem_value = { name = name, quality = quality }
            b.elem_tooltip = { type = "item", name = name, quality = quality }
        else
            b = container.add { type = "choose-elem-button", elem_type = type, item = name, name = button_name }
            b.elem_tooltip = { type = type, name = name }
        end
    else
        b = container.add { type = "choose-elem-button", elem_type = type, fluid = name, name = button_name }
        b.elem_tooltip = { type = type, name = name }
    end
    b.locked = true
    return b, type, name, temperature
end

-- Fire production change
---@param g Graph
function gutils.fire_production_data_change(g)
    tools.fire_user_event(commons.production_data_change_event, { g = g })
end

---@param g Graph
---@return {[string]:GProduct}
function gutils.get_output_products(g)
    ---@type {[string]:GProduct}
    local products = {}
    for _, recipe in pairs(g.selection) do
        if not recipe.is_product then
            for _, product in pairs(recipe.products) do
                local name = product.name
                products[name] = product
            end
        end
    end
    return products
end

local saved_graph_fields = {
    "preferred_machines",
    "preferred_modules",
    "preferred_beacon",
    "preferred_beacon_count",
    "preferred_beacon_modules",
    "preferred_fuels",
    "iovalues",
    "visibility",
    "color_index",
    "current_layer",
    "visible_layers",
    "show_products",
    "default_recipe_quality"

}

local saved_reciped_fields = {
    "name",
    "production_config",
    "line",
    "col",
    "layer",
    "mcount",
    "i_temperatures",
    "p_temperatures"
}

gutils.saved_graph_fields = saved_graph_fields

---@param g Graph
---@return SavingData
function gutils.create_saving_data(g)
    ---@type SavingData
    local saved = {}
    saved.config = {}
    for _, field in pairs(saved_graph_fields) do
        saved.config[field] = g[field]
    end

    saved.selection = {}
    if g.selection then
        for _, grecipe in pairs(g.selection) do
            local saved_recipe = {}
            for _, field in pairs(saved_reciped_fields) do
                saved_recipe[field] = grecipe[field]
            end
            table.insert(saved.selection, saved_recipe)
        end
    end
    saved.colors = {}
    for _, gproduct in pairs(g.products) do
        if gproduct.color then
            saved.colors[gproduct.name] = gproduct.color
        end
    end

    ---@type SavingComputation
    local computation = {
        product_outputs = g.product_outputs,
        product_inputs = g.product_inputs,
        total_energy = g.total_energy,
        energy_by_category = g.energy_by_category,
        energy_usage_per_s = g.energy_usage_per_s,
        bound_products = g.bound_products,
        real_manual_mode = g.real_manual_mode,
        production_failed = g.production_failed,
        production_recipes_failed = g.production_recipes_failed,
        machines = {}
    }
    if g.selection then
        for _, grecipe in pairs(g.selection) do
            local machine = grecipe.machine
            if machine then
                computation.machines[grecipe.name] = {
                    recipe_name = grecipe.name,
                    machine_name = machine.name,
                    machine_quality = machine.machine_quality,
                    recipe_quality = machine.recipe_quality,
                    count = machine.count,
                    config = machine.config,
                    speed = machine.speed,
                    productivity = machine.productivity,
                    consumption = machine.consumption,
                    pollution = machine.pollution,
                    quality = machine.quality,
                    theorical_craft_s = machine.theorical_craft_s,
                    limited_craft_s = machine.limited_craft_s,
                    produced_craft_s = machine.produced_craft_s,
                    craft_per_s = grecipe.craft_per_s
                }
            end
        end
    end
    saved.computation = computation

    return saved
end

---@param g Graph
---@param products {[string]:any}
---@return {[string]:GRecipe}
function gutils.get_connected_recipes(g, products)
    ---@type {[string]:GProduct}
    local to_scan = {}
    local done_scan = {}
    for product_name, _ in pairs(products) do
        local product = g.products[product_name]
        to_scan[product_name] = product
    end

    ---@type {[string]:GRecipe}
    local connected_recipes = {}
    while (true) do
        local product_name, gproduct = next(to_scan)
        if not product_name or not gproduct then break end
        to_scan[product_name] = nil
        done_scan[product_name] = true
        for _, grecipe in pairs(gproduct.product_of) do
            if g.selection[grecipe.name] then
                connected_recipes[grecipe.name] = grecipe
                for _, ingredient in pairs(grecipe.ingredients) do
                    if not done_scan[ingredient.name] then
                        to_scan[ingredient.name] = ingredient
                    end
                end
            end
        end
        for _, grecipe in pairs(gproduct.ingredient_of) do
            if grecipe.is_void and g.selection[grecipe.name] then
                connected_recipes[grecipe.name] = grecipe
            end
        end
    end
    return connected_recipes
end

---@param g Graph
---@param grecipe GRecipe
---@param col integer
---@param line integer
function gutils.set_colline(g, grecipe, col, line)
    local gcol
    if grecipe.col then
        gcol = g.gcols[grecipe.col]
        if gcol then
            gcol.line_set[grecipe.line] = nil
        end
    end

    gcol = g.gcols[col]
    if not gcol then
        gcol = {
            col = col,
            line_set = {}
        }
        g.gcols[col] = gcol
    end
    grecipe.line = line
    grecipe.col = col
    gcol.line_set[line] = grecipe

    if not gcol.min_line or line < gcol.min_line then
        gcol.min_line = line
    end
    if not gcol.max_line or line > gcol.max_line then
        gcol.max_line = line
    end
end

---@param g Graph
---@param col integer
---@param line integer
---@return GElement?
function gutils.get_element_at_position(g, col, line)
    local gcol = g.gcols[col]
    if not gcol then return nil end
    return gcol.line_set[line]
end

---@param player LuaPlayer
---@param recipe_name string
function gutils.set_cursor_stack(player, recipe_name)
    local g = gutils.get_graph(player)
    local layer
    if g.visibility == commons.visibility_layers then
        layer = g.current_layer
    end
    player.cursor_stack.clear()
    player.cursor_stack.set_stack { name = commons.recipe_symbol_name, count = 1 }
    player.cursor_stack.tags = { recipe_name = recipe_name, layer = layer }
end

---@param player LuaPlayer
function gutils.exit(player) end

---@param player LuaPlayer
---@param recipe_name string?
function gutils.enter(player, recipe_name) end

---@param g Graph
function gutils.clear(g)
    for _, grecipe in pairs(g.recipes) do
        if grecipe.entity and grecipe.entity.valid then
            grecipe.entity.destroy()
        end
    end
    g.recipes = {}
    g.products = {}
    g.selection = {}
    g.iovalues = {}
    g.color_index = 0
    g.product_outputs = nil
    g.product_inputs = nil
    g.production_failed = nil
    g.production_recipes_failed = nil
    g.bound_products = nil
    g.selected_recipe = nil
    g.lock_selected_recipe = nil
    g.rs_recipe = nil
    g.rs_product = nil
    g.move_recipe = nil
    g.recipes_productivities = nil
end

---@param g Graph
function gutils.clean_iovalues(g)
    if not g.selection then return end

    local all_products = {}
    local to_remove = {}
    for _, grecipe in pairs(g.selection) do
        for _, i in pairs(grecipe.ingredients) do
            all_products[i.name] = true
        end
        for _, p in pairs(grecipe.products) do
            all_products[p.name] = true
        end
    end

    for name, _ in pairs(g.iovalues) do
        if not all_products[name] then
            to_remove[name] = true
        end
    end

    for name, _ in pairs(to_remove) do
        g.iovalues[name] = nil
    end
end

local colors = commons.colors
local display_time = 5 * 60
local text_dist = 30

---@param player LuaPlayer
---@param recipe_name string?
---@param move_player boolean?
function gutils.show_machine(player, recipe_name, move_player)
    recipe_name = gutils.get_recipe_base_name(recipe_name)
    local g = gutils.get_graph(player)
    if not recipe_name then return end
    local grecipe = g.recipes[recipe_name]
    if not grecipe then return end

    local surface, player_position = gutils.get_real_surface(player)
    if not surface or not player_position then return end
    local show_machine_radius = settings.get_player_settings(player)["factory_graph-scan-radius"].value
    local entities = surface.find_entities_filtered {
        type = { "furnace", "assembling-machine", "rocket-silo" },
        position = player_position, radius = show_machine_radius
    }
    local count = 0
    if #entities > 0 then
        local main_color = colors.main
        local ingredient_color = colors.ingredient
        local product_color = colors.production

        local i_map = {}
        for _, i in pairs(grecipe.ingredients) do
            for r_name, r in pairs(i.product_of) do
                i_map[r_name] = { recipe = r, product = i }
            end
        end

        local p_map = {}
        for _, p in pairs(grecipe.products) do
            for r_name, r in pairs(p.ingredient_of) do
                p_map[r_name] = { recipe = r, product = p }
            end
        end

        i_map[recipe_name] = nil
        p_map[recipe_name] = nil

        local function draw_entity(entity, color)
            local w = entity.tile_width / 2
            local h = entity.tile_height / 2
            rendering.draw_rectangle {
                surface = surface,
                color = color,
                left_top = { entity = entity, offset = { -w, -h } },
                right_bottom = { entity = entity, offset = { w, h } },
                width = 2,
                time_to_live = display_time
            }
        end

        local main_entity
        local ingredient_links = {}
        local product_links = {}
        local player_pos = player_position
        local dist
        for _, entity in pairs(entities) do
            local crecipe = entity.get_recipe() or (entity.type == "furnace" and entity.previous_recipe and entity.previous_recipe.name)
            if crecipe then
                local cname = crecipe.name
                if cname == recipe_name then
                    draw_entity(entity, main_color)
                    local newdist = tools.distance(player_pos, entity.position)
                    if not main_entity or newdist < dist then
                        main_entity = entity
                        dist = newdist
                    end
                    count = count + 1
                elseif i_map[cname] then
                    draw_entity(entity, ingredient_color)
                    local p = i_map[cname]
                    table.insert(ingredient_links, { entity = entity, recipe = p.recipe, product = p.product })
                elseif p_map[cname] then
                    draw_entity(entity, product_color)
                    local p = p_map[cname]
                    table.insert(product_links, { entity = entity, recipe = p.recipe, product = p.product })
                end
            end
        end
        if main_entity then
            local mp = main_entity.position
            local mx = mp.x
            local my = mp.y
            local function draw_link(color, other, product)
                local op = other.position
                local ox = op.x
                local oy = op.y
                rendering.draw_line {
                    color = color,
                    from = mp,
                    to = op,
                    surface = surface,
                    time_to_live = display_time,
                    width = 2,
                    draw_on_ground = false
                }
                local dd = tools.distance(mp, op)
                local textpos
                if dd < text_dist then
                    textpos = { x = (mx + ox) / 2, y = (my + oy) / 2 }
                else
                    local ux = mx + (ox - mx) / dd * text_dist / 2
                    local uy = my + (oy - my) / dd * text_dist / 2
                    textpos = { x = ux, y = uy }
                end

                local radius = 1
                rendering.draw_circle {
                    surface = surface,
                    color = { 0, 0, 0 },
                    filled = true,
                    time_to_live = display_time,
                    radius = radius,
                    target = textpos
                }

                rendering.draw_circle {
                    surface = surface,
                    color = color,
                    filled = false,
                    time_to_live = display_time,
                    radius = radius,
                    target = textpos,
                    width = 2,
                }

                local text = tools.text_sprite(tools.id_to_signal(product.name))
                rendering.draw_text {
                    text = text,
                    surface = surface,
                    target = textpos,
                    color = color,
                    orientation = 0,
                    alignment = "center",
                    vertical_alignment = "middle",
                    time_to_live = display_time,
                    use_rich_text = true,
                    scale = 1.8
                }
            end
            for _, i in pairs(ingredient_links) do
                draw_link(ingredient_color, i.entity, i.product)
            end
            for _, p in pairs(product_links) do
                draw_link(product_color, p.entity, p.product)
            end
            if move_player and main_entity and surface == player.surface then
                if tools.distance(player.position, main_entity.position) > 30 then
                    player.set_controller {
                        type = defines.controllers.remote,
                        position = main_entity.position,
                        surface = player.surface
                    }
                end
            end
        end
    end
    player.print({ np("machine_report"), tostring(count) })
end

---@param player LuaPlayer
---@return GRecipe?
---@return Graph?
function gutils.get_selected_recipe_in_graph(player)
    local g = gutils.get_graph(player)
    if not g then return nil end

    local entity = player.selected
    if not entity or not entity.valid then return nil end

    if not recipe_entity_names[entity.name] then return nil end

    ---@type GRecipe
    local grecipe = g.entity_map[entity.unit_number]
    if not grecipe then return nil end

    return grecipe, g
end

---@param player LuaPlayer
function gutils.show_machine_from_selection(player)
    ---@type GRecipe
    local grecipe, g = gutils.get_selected_recipe_in_graph(player)
    if not grecipe then return end

    gutils.refresh_machine_list(g, grecipe.name)
    gutils.exit(player)
    gutils.show_machine(player, grecipe.name, true)
end

---@param g Graph
---@param recipe_name string?
function gutils.refresh_machine_list(g, recipe_name)
    ---@type BackgroundCommand
    local command = {
        event_name = commons.refresh_machine_list,
        player = g.player,
        g = g,
        recipe_name = recipe_name,
    }
    tools.background_exec(command)
end

---@param player LuaPlayer
---@return {[string]:boolean}
function gutils.get_scanned_recipes(player)
    local vars = tools.get_vars(player)

    ---@type {[string]:boolean}?
    local scanned_recipes = vars.scanned_recipes
    if scanned_recipes then
        return scanned_recipes
    end

    local surface, player_position = gutils.get_real_surface(player)
    if not surface or not player_position then return {} end
    local show_machine_radius = settings.get_player_settings(player)["factory_graph-scan-radius"].value
    local entities = surface.find_entities_filtered {
        type = { "furnace", "assembling-machine", "rocket-silo" },
        position = player_position, radius = show_machine_radius
    }

    ---@type {[string]:boolean}
    scanned_recipes = {}
    for _, entity in pairs(entities) do
        local crecipe = entity.get_recipe() or (entity.type == "furnace" and entity.previous_recipe and entity.previous_recipe.name)
        if crecipe then
            scanned_recipes[crecipe.name] = true
        end
    end
    vars.scanned_recipes = scanned_recipes
    return scanned_recipes
end

---@param player LuaPlayer
---@return LuaSurface?
---@return MapPosition?
function gutils.get_real_surface(player)
    local vars = tools.get_vars(player)
    local surface = player.surface
    local g = gutils.get_graph(player)
    if g == nil then return nil, nil end
    if surface ~= g.surface then
        return surface, player.position
    else
        ---@type Extern
        local extern = vars.extern
        if extern and extern.surface and extern.surface.valid then
            return extern.surface, extern.position
        end
        if player.physical_surface then
            return player.physical_surface, player.physical_position
        end
        return game.surfaces("nauvis"), { 0, 0 }
    end
end

---@param prototype LuaEntityPrototype|LuaRecipePrototype?
---@param surface LuaSurface?
---@return boolean
function gutils.is_authorized_on_surface(prototype, surface)
    if not prototype or not surface or not surface.valid then
        return true
    end
    local conditions = prototype.surface_conditions
    if not conditions then
        return true
    end
    for _, cond in pairs(conditions) do
        local value = surface.get_property(cond.property)
        if (cond.min and value < cond.min) or (cond.max and value > cond.max) then
            return false
        end
    end
    return true
end

---@param player LuaPlayer
---@param machines MachineInfo[]?
---@return MachineInfo[]
function gutils.filter_machines_by_surface(player, machines)
    if not machines then return {} end
    local vars = tools.get_vars(player)
    if not vars.filter_machines_by_surface then
        return machines
    end
    local surface = gutils.get_real_surface(player)
    if not surface or not surface.valid then
        return machines
    end
    local filtered = {}
    for _, m in pairs(machines) do
        if gutils.is_authorized_on_surface(prototypes.entity[m.name], surface) then
            table.insert(filtered, m)
        end
    end
    return filtered
end

function gutils.clear_scanned_recipes(data)
    for _, player in pairs(game.players) do
        local vars = tools.get_vars(player)
        vars.scanned_recipes = nil
        local g = gutils.get_graph(player)
        if g then
            gutils.refresh_machine_list(g, nil)
        end
    end
end

tools.register_user_event(commons.clear_scanned_recipes, gutils.clear_scanned_recipes)

---@param player LuaPlayer
---@param refresh boolean?
function gutils.reset_scanned_recipes(player, refresh)
    local vars = tools.get_vars(player)
    vars.scanned_recipes = nil
    if refresh then
        local g = gutils.get_graph(player)
        if g then
            gutils.refresh_machine_list(g, nil)
        end
    end
end

function gutils.post_clear_scanned_recipes()
    ---@type BackgroundCommand
    local command = {
        event_name = commons.clear_scanned_recipes,
        player = nil
    }
    tools.background_exec(command)
end

tools.on_event(defines.events.on_player_changed_position,
    ---@param e EventData.on_player_changed_position
    function(e)
        local player = game.players[e.player_index]
        local surface = gutils.get_real_surface(player)
        if not surface then return end
        if surface ~= player.surface then return end

        local vars = tools.get_vars(player)
        local player_position = player.position

        local position = vars.scanned_position
        if position then
            if math.max(math.abs(position.x - player_position.x), math.abs(position.y - player_position.y)) < 10 then
                return
            end
        end
        vars.scanned_position = player_position
        gutils.reset_scanned_recipes(player, true)
    end
)

---@param player LuaPlayer
---@return LuaInventory?
function gutils.get_player_inventory(player)
    local character = gutils.get_character(player)

    ---@type LuaInventory?
    local inv
    if character then
        return character.get_main_inventory()
    end
    return nil
end

---@param player LuaPlayer
---@return LuaEntity?
function gutils.get_character(player)
    ---@type LuaEntity
    local character = player.character
    if character then return character end

    local vars = tools.get_vars(player)

    ---@type Extern?
    local extern = vars.extern
    if extern and extern.character and extern.character.valid then
        character = extern.character
    end

    return character
end

---@param player LuaPlayer
---@param  item string
---@param  count integer
---@return {[string]:integer}?
---@return {[string]:integer}?
---@return {[string]:integer}?
function gutils.find_missing_ingredients(player, item, count)
    local character = gutils.get_character(player)
    if not character then return nil, nil end
    return tools.find_missing_ingredients(character, { [item] = count })
end

---@param player LuaPlayer
---@param machine_entity LuaEntityPrototype
---@param machine_count integer?
---@return table
function gutils.create_machine_tooltip(player, machine_entity, machine_count)
    local parts = { "" }
    if not machine_count then machine_count = 1 end
    if machine_entity and machine_entity.items_to_place_this then
        local machine_item = machine_entity.items_to_place_this[1]
        if machine_item then
            local missing, used, inv = gutils.find_missing_ingredients(player, machine_item.name, machine_count)

            if not used then
                local machine_recipes =
                    prototypes.get_recipe_filtered { {
                        filter = "has-product-item",
                        elem_filters = { { filter = "name", name = machine_item.name } } } }

                local machine_recipe
                for _, mp in pairs(machine_recipes) do
                    machine_recipe = mp
                    break
                end
                if machine_recipe then
                    local ingredients = machine_recipe.ingredients
                    for _, p in pairs(ingredients) do
                        local amount = p.amount or
                            ((p.amount_max >= p.amount_min and (p.amount_max + p.amount_min) / 2 or p.amount_min))
                        amount = amount + (p.extra_count_fraction or 0)
                        local label = gutils.get_product_name(player, p.type .. "/" .. p.name)
                        local ptext = {
                            np("machine_product_tooltip"),
                            amount, label, "[" .. p.type .. "=" .. p.name .. "]" }
                        if #parts < 15 then
                            table.insert(parts, ptext)
                        else
                            break
                        end
                    end
                end
            else
                inv = inv or {}
                local mcount = "0"
                if inv[machine_item.name] then mcount = tostring(inv[machine_item.name]) end
                table.insert(parts, { np("from_inventory"), mcount })
                for name, count in pairs(missing) do
                    local label = gutils.get_product_name(player, "item/" .. name)
                    local ptext = { np("machine_product_missing_tooltip"), count, label, "[item=" .. name .. "]" }
                    if #parts < 15 then
                        table.insert(parts, ptext)
                    end
                end
                for name, count in pairs(used) do
                    local label = gutils.get_product_name(player, "item/" .. name)
                    local ptext = { np("machine_product_tooltip"), count, label, "[item=" .. name .. "]" }
                    if #parts < 15 then
                        table.insert(parts, ptext)
                    else
                        break
                    end
                end
            end
        end
    end
    return parts
end

---@param player LuaPlayer
---@param position MapPosition
function gutils.teleport(player, position)
    local surface = player.surface
    local zoom = player.zoom
    player.set_controller { type = defines.controllers.remote, position = position, surface = surface }
    player.zoom = zoom
end

---@param player LuaPlayer
---@param item string
---@param count integer
---@return integer?
---@return string?
function gutils.craft(player, item, count)
    local recipes = prototypes.get_recipe_filtered { { filter = "has-product-item",
        elem_filters = { { filter = "name", name = item } } } }

    if not count then
        count = 1
    end
    if not player.character then
        return nil
    end
    local crafting_categories = player.character.prototype.crafting_categories
    local function is_crafting_category(categories)
        if not categories then return false end
        for _, c in pairs(categories) do
            if crafting_categories[c] then
                return true
            end
        end
        return false
    end

    if #recipes > 0 and crafting_categories then
        for recipe_name, recipe in pairs(recipes) do
            if is_crafting_category(recipe.categories) then
                local missing = gutils.find_missing_ingredients(player, item, count)
                if missing and table_size(missing) > 0 then
                    for name, count in pairs(missing) do
                        local label = translations.get_item_name(player.index, name)
                        player.create_local_flying_text {
                            text = { np("missing_ingredient"), count, "[item=" .. name .. "]", label },
                            color = { 1, 0, 0 },
                            create_at_cursor = true,
                            speed = 2
                        }
                    end
                else
                    local inv = player.character.get_main_inventory()
                    local inv_count = 0
                    if inv then
                        inv_count = inv.get_item_count(item)
                    end
                    if count < 0 then count = -count end
                    local craft_count = player.begin_crafting { recipe = recipe_name, count = count }
                    player.print { np("craft"), count, "[item=" .. item .. "]", inv_count }
                    return craft_count, recipe_name.name
                end
            end
        end
    end
    return nil
end

local fluid_temperatures_cache

---@param fluid_name string
---@return {[number]:boolean}?
function gutils.get_fluid_temperatures(fluid_name)
    if not fluid_temperatures_cache then
        fluid_temperatures_cache = {}
        for _, recipe in pairs(prototypes.recipe) do
            if recipe.products then
                for _, p in pairs(recipe.products) do
                    if p.type == "fluid" and p.temperature then
                        local tmap = fluid_temperatures_cache[p.name]
                        if not tmap then
                            tmap = {}
                            fluid_temperatures_cache[p.name] = tmap
                        end
                        tmap[p.temperature] = true
                    end
                end
            end
        end
    end
    return fluid_temperatures_cache[fluid_name]
end

---@param g Graph
---@param gproduct GProduct
---@param temperature number
---@return GProduct
function gutils.get_derived_product(g, gproduct, temperature)
    local gname = gproduct.name .. "/" .. tostring(temperature)
    local derived = g.products[gname]
    if derived then
        return derived
    end

    if temperature == commons.default_temperature then
        return gproduct
    end

    ---@type GProduct
    local derived_product = {
        name = gname,
        ingredient_of = {},
        product_of = {},
        temperature = temperature,
        derived_from = gproduct
    }
    g.products[gname] = derived_product
    return derived_product
end

---@param grecipe_name string
---@param i_temperatures {[string]:number}?
---@param p_temperatures {[string]:number}?
---@return string, boolean?
function gutils.get_derived_name(grecipe_name, i_temperatures, p_temperatures)
    local args = ""
    local has_temperature
    if i_temperatures then
        for ndx, temperature in pairs(i_temperatures) do
            args = args .. "<" .. ndx .. "=" .. tostring(temperature)
            has_temperature = true
        end
    end
    if p_temperatures then
        for ndx, temperature in pairs(p_temperatures) do
            args = args .. ">" .. ndx .. "=" .. tostring(temperature)
            has_temperature = true
        end
    end
    local derived_name = grecipe_name .. "/" .. args
    return derived_name, has_temperature
end

---@param g Graph
---@param grecipe GRecipe
---@param i_temperatures {[string]:number}?
---@param p_temperatures {[string]:number}?
---@return table
function gutils.get_derived_recipe(g, grecipe, i_temperatures, p_temperatures)
    if grecipe.derived_from then
        return grecipe
    end

    local derived_name, has_temperature = gutils.get_derived_name(grecipe.name, i_temperatures, p_temperatures)
    if not has_temperature then return grecipe end

    ---@type GRecipe
    local derived = g.recipes[derived_name]
    if derived then
        return derived
    end

    derived = {
        name = derived_name,
        ingredients = {},
        products = {},
        visible = false,
        order = 1,
        hidden = grecipe.hidden,
        enabled = grecipe.enabled,
        layer = grecipe.layer,
        derived_from = grecipe,
        i_temperatures = tools.table_dup(i_temperatures),
        p_temperatures = tools.table_dup(p_temperatures),
    }
    g.recipes[derived_name] = derived

    for index, i in pairs(grecipe.ingredients) do
        local ingredient = i
        if i.temperatures then
            local temperature = grecipe.i_temperatures and grecipe.i_temperatures[tostring(index)]
            if temperature then
                ingredient = gutils.get_derived_product(g, ingredient, temperature)
            end
        end
        table.insert(derived.ingredients, ingredient)
        ingredient.ingredient_of[derived_name] = derived
    end

    for index, p in pairs(grecipe.products) do
        local product = p
        if p.temperatures then
            local temperature = grecipe.p_temperatures and grecipe.p_temperatures[tostring(index)]
            if temperature then
                product = gutils.get_derived_product(g, product, temperature)
            end
        end
        table.insert(derived.products, product)
        product.product_of[derived_name] = derived
    end

    return derived
end

---@param g Graph
---@param recipe_name string
---@return GRecipe?
function gutils.get_instanced_recipe(g, recipe_name)
    local grecipe = g.recipes[recipe_name]
    if not grecipe then return nil end
    if not grecipe.use_temperature then return grecipe end

    local name = gutils.get_derived_name(grecipe.name, grecipe.i_temperatures, grecipe.p_temperatures)
    local grecipe = g.recipes[name]
    return grecipe
end

local fluid_recipe_pattern = tools.fluid_recipe_pattern

---@param grecipe_name string
---@return (LuaRecipePrototype|VirtualRecipeDef)?
function gutils.get_recipe_prototype(grecipe_name)
    local recipe = prototypes.recipe[grecipe_name]
    if recipe then return recipe end

    local vdef = virtual_recipes.get_def(grecipe_name)
    if vdef then return vdef end

    local name = string.gmatch(grecipe_name, "([^/]+)")()
    if name then return prototypes.recipe[name] end
    return nil
end

---@param force LuaForce?
---@return string[]
function gutils.get_unlocked_qualities(force)
    local result = {}
    local list = {}
    for name, qproto in pairs(prototypes.quality) do
        if not qproto.hidden and (not force or force.is_quality_unlocked(qproto)) then
            table.insert(list, { name = name, level = qproto.level })
        end
    end
    table.sort(list, function(a, b) return a.level < b.level end)
    for _, q in ipairs(list) do
        table.insert(result, q.name)
    end
    return result
end

---@param force LuaForce?
---@param base_quality string?
---@param q number
---@return {quality:string, factor:number}[]
function gutils.get_quality_distribution(force, base_quality, q)
    base_quality = base_quality or "normal"
    if not q or q <= 0 then
        return { { quality = base_quality, factor = 1 } }
    end
    q = math.min(1, q)
    local qualities = gutils.get_unlocked_qualities(force)
    local start_idx = 1
    for i, name in ipairs(qualities) do
        if name == base_quality then
            start_idx = i
            break
        end
    end
    if start_idx >= #qualities then
        return { { quality = base_quality, factor = 1 } }
    end
    local dist = { { quality = base_quality, factor = 1 - q } }
    local remaining = q
    for i = start_idx + 1, #qualities do
        local factor
        if i == #qualities then
            factor = remaining
        else
            factor = remaining * 0.9
            remaining = remaining * 0.1
        end
        if factor > 0 then
            table.insert(dist, { quality = qualities[i], factor = factor })
        end
    end
    return dist
end

---@param grecipe GRecipe?
---@return boolean
function gutils.has_item_ingredient(grecipe)
    if not grecipe or not grecipe.ingredients then
        return false
    end
    for _, ing in pairs(grecipe.ingredients) do
        if string.find(ing.name, "^item/") then
            return true
        end
    end
    return false
end

---@param g Graph
---@param grecipe GRecipe
---@param machine ProductionMachine?
---@return boolean changed
function gutils.sync_recipe_quality_products(g, grecipe, machine)
    if not grecipe or grecipe.is_product then
        return false
    end

    local force = g.player and g.player.force
    local base_q = "normal"
    if gutils.has_item_ingredient(grecipe) then
        base_q = grecipe.recipe_quality
            or (machine and machine.recipe_quality)
            or (grecipe.production_config and grecipe.production_config.recipe_quality)
            or g.default_recipe_quality
            or "normal"
    end

    -- 1. Sync ingredients: machine with quality base_q only accepts items of quality base_q
    local old_ing_names = {}
    local new_ingredients = {}
    for _, ing in pairs(grecipe.ingredients) do
        table.insert(old_ing_names, ing.name)
        local base_ing = ing.derived_from or ing
        ing.ingredient_of[grecipe.name] = nil
        local target_ing = base_ing
        if base_q ~= "normal" and string.find(base_ing.name, "^item/") then
            target_ing = gutils.get_derived_quality_product(g, base_ing, base_q, true)
        end
        target_ing.ingredient_of[grecipe.name] = grecipe
        table.insert(new_ingredients, target_ing)
    end

    local changed = (#new_ingredients ~= #old_ing_names)
    if not changed then
        for i, ing in ipairs(new_ingredients) do
            if ing.name ~= old_ing_names[i] then
                changed = true
                break
            end
        end
    end
    grecipe.ingredients = new_ingredients

    -- 2. Sync products: base_products at base_q, plus higher qualities when machine.quality > 0
    local old_prod_set = {}
    local base_products = {}
    local seen_base = {}
    local base_p_map = {}
    for _, p in pairs(grecipe.products) do
        old_prod_set[p.name] = true
        p.product_of[grecipe.name] = nil
        local base_name = gutils.get_product_base_name(p.name) or p.name
        local base_p = p.derived_from
        if not base_p then
            if base_name == p.name then
                base_p = p
            else
                base_p = g.products[base_name]
                if not base_p then
                    base_p = { name = base_name, ingredient_of = {}, product_of = {}, is_root = true, used = true }
                    g.products[base_name] = base_p
                end
            end
        end
        if not seen_base[base_p.name] then
            seen_base[base_p.name] = true
            table.insert(base_products, base_p)
        end
    end

    local new_products = {}
    for _, bp in ipairs(base_products) do
        local target_p = bp
        if base_q ~= "normal" and string.find(bp.name, "^item/") then
            target_p = gutils.get_derived_quality_product(g, bp, base_q, true)
        end
        target_p.product_of[grecipe.name] = grecipe
        target_p.is_root = nil
        table.insert(new_products, target_p)
    end

    local q = machine and machine.quality or 0
    if q > 0 then
        local dist = gutils.get_quality_distribution(force, base_q, q)
        for _, entry in ipairs(dist) do
            if entry.quality ~= base_q then
                for _, bp in ipairs(base_products) do
                    if string.find(bp.name, "^item/") then
                        local qp = gutils.get_derived_quality_product(g, bp, entry.quality, true)
                        qp.product_of[grecipe.name] = grecipe
                        qp.is_root = nil
                        table.insert(new_products, qp)
                    end
                end
            end
        end
    end

    if #new_products ~= #grecipe.products then
        changed = true
    elseif not changed then
        for _, p in ipairs(new_products) do
            if not old_prod_set[p.name] then
                changed = true
                break
            end
        end
    end
    grecipe.products = new_products
    return changed
end

---@param g Graph
---@param gproduct GProduct
---@param quality string
---@param cache boolean?
---@return GProduct
function gutils.get_derived_quality_product(g, gproduct, quality, cache)
    local base_name = gutils.get_product_base_name(gproduct.name) or gproduct.name
    if not string.find(base_name, "^item/") then
        return gproduct
    end
    if cache == nil then cache = true end

    local base_prod = gproduct
    if base_name ~= gproduct.name then
        base_prod = gproduct.derived_from or g.products[base_name]
        if not base_prod then
            base_prod = { name = base_name, ingredient_of = {}, product_of = {}, is_root = true, used = cache and true or nil }
            if cache then
                g.products[base_name] = base_prod
            end
        end
    end
    if not quality or quality == "normal" then
        return base_prod
    end

    local qname = base_name .. "/=/" .. quality
    local derived = g.products[qname]
    if derived then
        if cache then derived.used = true end
        return derived
    end

    ---@type GProduct
    local derived_product = {
        name = qname,
        ingredient_of = {},
        product_of = {},
        quality = quality,
        derived_from = base_prod,
        used = cache and true or nil
    }
    if cache then
        g.products[qname] = derived_product
    end
    return derived_product
end

---@param g Graph
---@param grecipe GRecipe
---@param target_quality string
---@param quality_percent number?
---@param cache boolean?
---@return GRecipe
function gutils.get_quality_recipe(g, grecipe, target_quality, quality_percent, cache)
    if not target_quality or target_quality == "normal" then
        return grecipe
    end
    if cache == nil then cache = true end
    local base = grecipe.quality_from or grecipe
    local qname = base.name .. "/@/" .. target_quality

    if cache and g.recipes[qname] then
        local existing = g.recipes[qname]
        existing.used = true
        if quality_percent ~= nil then
            existing.quality_percent = quality_percent
        end
        return existing
    end

    ---@type GRecipe
    local derived = {
        name = qname,
        ingredients = {},
        products = {},
        visible = cache and true or nil,
        order = 1,
        hidden = base.hidden,
        enabled = base.enabled,
        layer = base.layer,
        used = cache and true or nil,
        quality_from = base,
        recipe_quality = target_quality,
        quality_percent = quality_percent,
        virtual_type = base.virtual_type,
        virtual_entity = base.virtual_entity,
        virtual_fluid = base.virtual_fluid,
        production_config = base.production_config and tools.table_dup(base.production_config) or nil
    }

    for _, i in pairs(base.ingredients) do
        local qi = gutils.get_derived_quality_product(g, i, target_quality, cache)
        table.insert(derived.ingredients, qi)
        if cache then
            qi.ingredient_of[qname] = derived
        end
    end

    for _, p in pairs(base.products) do
        local qp = gutils.get_derived_quality_product(g, p, target_quality, cache)
        table.insert(derived.products, qp)
        if cache then
            qp.product_of[qname] = derived
            qp.is_root = nil
        end
    end

    if cache then
        g.recipes[qname] = derived
    end
    return derived
end

---@param grecipe_name string
---@return string
function gutils.get_recipe_base_name(grecipe_name)
    local name = string.gmatch(grecipe_name, "([^/]+)")()
    return name
end

---@param product_name string?
---@return string?
function gutils.get_product_base_name(product_name)
    if not product_name then return nil end
    local base_name = string.gmatch(product_name, "([^/]+/[^/]+)")()
    return base_name
end

---@param product_name string
---@return string?
---@return string?
function gutils.split_name(product_name)
    local type, name = string.gmatch(product_name, tools.product_pattern)()
    return type, name
end

return gutils
