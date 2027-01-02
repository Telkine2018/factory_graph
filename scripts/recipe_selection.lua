local commons = require("scripts.commons")
local tools = require("scripts.tools")
local translations = require("scripts.translations")
local gutils = require("scripts.gutils")

local drawing = require("scripts.drawing")
local graph = require("scripts.graph")
local production = require("scripts.production")
local virtual_recipes = require("scripts.virtual_recipes")

local debug = tools.debug
local prefix = commons.prefix

local recipe_selection = {}

local function np(name)
    return prefix .. "-recipe_selection." .. name
end


local ingredient_button_style = commons.buttons.ingredient
local product_button_style = commons.buttons.product
local recipe_button_style = commons.buttons.recipe
local label_style_name = prefix .. "_count_label_bottom"

local recipe_selection_frame_name = np("recipe_selection_frame")
local recipe_picker_frame_name = np("recipe_picker_frame")
local recipe_picker_backdrop_name = np("recipe_picker_backdrop")
local cb_name = np("cb")

-- tools.add_panel_name(recipe_selection_frame_name)

local general_button_size = commons.general_button_size

local action_used_in_recipe = commons.action_used_in_recipe
local action_path_to_build = commons.action_path_to_build
local action_consumer = commons.action_consumer
local action_producer = commons.action_producer
local action_in_selection = commons.action_in_selection

---@param options RecipeSelectionOptions
local function load_base(options)
    local product = options.product
    if product and product.derived_from then product = product.derived_from end
    options.product = product

    local recipe = options.recipe
    if recipe and recipe.derived_from then recipe = recipe.derived_from end
    options.recipe = recipe
end

---@param g Graph
---@param g Graph
---@param product_name string
---@param action integer
---@return {[string]:GRecipe}
local function find_recipes_for_product(g, product_name, action)
    local recipes = {}
    local ptype, pname = gutils.split_name(product_name)
    local pquality = string.match(product_name, "/=/([^/]+)$")
    if g.player and pquality then
        tools.get_vars(g.player).rs_target_quality = pquality
    end
    local target_q = (g.player and tools.get_vars(g.player).rs_target_quality) or pquality or g.default_recipe_quality or "normal"
    local gproduct = g.products[product_name]

    local function add_candidate(rname)
        local base_grecipe = graph.get_or_create_recipe(g, rname, true)
        if not base_grecipe then return end
        local target_name = rname
        if target_q ~= "normal" and not base_grecipe.virtual_type and not base_grecipe.is_product and gutils.has_item_ingredient(base_grecipe) then
            target_name = rname .. "/@/" .. target_q
        end
        if not recipes[target_name] then
            local grecipe = (target_name == rname) and base_grecipe or graph.get_or_create_recipe(g, target_name, true)
            if grecipe then
                recipes[target_name] = grecipe
            end
        end
    end

    if ptype and pname then
        if action == 1 or action == 3 then
            local filter_name = ptype == "item" and "has-ingredient-item" or "has-ingredient-fluid"
            local list = prototypes.get_recipe_filtered { { filter = filter_name, elem_filters = { { filter = "name", name = pname } } } }
            for rname in pairs(list) do
                add_candidate(rname)
            end
        end
        if action == 1 or action == 4 or action == 2 then
            local filter_name = ptype == "item" and "has-product-item" or "has-product-fluid"
            local list = prototypes.get_recipe_filtered { { filter = filter_name, elem_filters = { { filter = "name", name = pname } } } }
            for rname in pairs(list) do
                add_candidate(rname)
            end
        end
        if graph.get_virtual_recipes_for_product then
            local vrecipes = graph.get_virtual_recipes_for_product(g, product_name, action)
            for rname, grecipe in pairs(vrecipes) do
                recipes[rname] = grecipe
            end
        end
        if gproduct then
            for _, grecipe in pairs(gproduct.ingredient_of) do
                if action == 1 or action == 3 then
                    recipes[grecipe.name] = grecipe
                end
            end
            for _, grecipe in pairs(gproduct.product_of) do
                if action == 1 or action == 4 or action == 2 then
                    recipes[grecipe.name] = grecipe
                end
            end
        end
    end
    return recipes
end

---@param grecipe GRecipe
---@param product_name string
---@return boolean is_ingredient, boolean is_product
local function recipe_has_product(grecipe, product_name)
    local is_ing, is_prod = false, false
    if grecipe.ingredients then
        for _, i in pairs(grecipe.ingredients) do
            if i.name == product_name then
                is_ing = true
                break
            end
        end
    end
    if grecipe.products then
        for _, p in pairs(grecipe.products) do
            if p.name == product_name then
                is_prod = true
                break
            end
        end
    end
    return is_ing, is_prod
end

---@param options RecipeSelectionOptions
---@return table<string, GRecipe>?
function load_initial_recipes(g, options)
    local recipes = {}

    load_base(options)
    local product = options.product
    local recipe = options.recipe

    if product and options.related_to_product then
        for name, i_recipe in pairs(product.ingredient_of) do
            if i_recipe.visible and not i_recipe.is_product then
                recipes[name] = i_recipe
            end
        end
        for name, p_recipe in pairs(product.product_of) do
            if p_recipe.visible and not p_recipe.is_product then
                recipes[name] = p_recipe
            end
        end
    elseif product and recipe then
        local is_ing, is_prod = recipe_has_product(recipe, product.name)
        if g.visibility == commons.visibility_all then
            if is_prod or product.product_of[recipe.name] then
                for name, i_recipe in pairs(product.ingredient_of) do
                    recipes[name] = i_recipe
                end
            end
            if is_ing or product.ingredient_of[recipe.name] then
                for name, p_recipe in pairs(product.product_of) do
                    recipes[name] = p_recipe
                end
            end
        else
            local action = 1
            if is_ing and not is_prod then
                action = 4
            elseif is_prod and not is_ing then
                action = 3
            end
            recipes = find_recipes_for_product(g, product.name, action)
        end
        recipes[recipe.name] = nil
        if g.show_only_researched then
            recipes = gutils.filter_enabled_recipe(recipes)
        else
            recipes = gutils.filter_non_product_recipe(recipes)
        end
        local recipe_count = table_size(recipes)
        if recipe_count == 0 then return end
    elseif product and not recipe then
        if g.visibility == commons.visibility_all then
            if not options.only_product then
                for name, i_recipe in pairs(product.ingredient_of) do
                    recipes[name] = i_recipe
                end
            end
            for name, p_recipe in pairs(product.product_of) do
                recipes[name] = p_recipe
            end
        else
            local action = options.only_product and 4 or 1
            recipes = find_recipes_for_product(g, product.name, action)
        end
        if g.show_only_researched then
            recipes = gutils.filter_enabled_recipe(recipes)
        else
            recipes = gutils.filter_non_product_recipe(recipes)
        end
        local recipe_count = table_size(recipes)
        if recipe_count == 0 then return end
    elseif recipe then
        recipes = { recipe }
    end
    recipes = gutils.filter_candidate_recipes(recipes, g)
    return recipes
end

---@param player LuaPlayer
---@param recipe_name string?
---@param product_name string?
---@param action integer?
local function push_history_with_names(player, recipe_name, product_name, action)
    if not recipe_name and not product_name then
        return
    end
    local vars = tools.get_vars(player)
    local history = vars.recipe_history
    if not history then
        history = {}
        vars.recipe_history = history
        vars.recipe_history_index = 0
    end

    local index = vars.recipe_history_index
    if index > 0 then
        local top = history[index]
        if top.recipe_name == recipe_name and top.product_name == product_name and top.action == action then
            return
        end
    end

    --[[
        history: [h1 h2]
        index: 1
    ]]
    while #history > index do
        table.remove(history, index + 1)
    end
    while #history > 20 do
        table.remove(history, 1)
        index = index - 1
    end

    table.insert(history, { product_name = product_name, recipe_name = recipe_name, action = action })
    index = index + 1
    vars.recipe_history_index = index
end

---@param player LuaPlayer
---@param gproduct GProduct?
---@param grecipe GRecipe?
---@param action integer?
local function push_history(player, gproduct, grecipe, action)
    local recipe_name = grecipe and grecipe.name
    local product_name = gproduct and gproduct.name

    push_history_with_names(player, recipe_name, product_name, action)
end

---@param player LuaPlayer
local function backward_history(player)
    local vars = tools.get_vars(player)
    local history = vars.recipe_history
    if not history then
        return
    end

    local index = vars.recipe_history_index
    if index < 2 then return end

    index = index - 1
    local top = history[index]
    vars.recipe_history_index = index
    local g = gutils.get_graph(player)
    local gproduct = top.product_name and g.products[top.product_name]
    local grecipe = top.recipe_name and g.recipes[top.recipe_name]
    local action = top.action
    recipe_selection.open(g, { product = gproduct, recipe = grecipe, nohistory = true, action = action })
end

---@param player LuaPlayer
local function clear_history(player)
    local vars = tools.get_vars(player)
    local history = vars.recipe_history
    if not history then
        return
    end
    local vars = tools.get_vars(player)
    local history = {}
    vars.recipe_history = history
    vars.recipe_history_index = 0
end

---@param player LuaPlayer
local function forward_history(player)
    local vars = tools.get_vars(player)
    local history = vars.recipe_history
    if not history then
        return
    end

    local index = vars.recipe_history_index
    if index >= #history then return end

    index = index + 1
    local top = history[index]
    vars.recipe_history_index = index
    local g = gutils.get_graph(player)
    local gproduct = top.product_name and g.products[top.product_name]
    local grecipe = top.recipe_name and g.recipes[top.recipe_name]
    local action = top.action
    recipe_selection.open(g, { product = gproduct, recipe = grecipe, action = action })
end

---@class RecipeSelectionOptions
---@field g Graph?
---@field product GProduct?
---@field recipe GRecipe?
---@field only_product boolean?
---@field nohistory boolean?
---@field related_to_product boolean?
---@field action integer
---@field if_opened boolean?

---@param names string[]
---@return table[]
local function name_or_empty_filter(names)
    return { { filter = "name", name = names } }
end

local history_created_cache = {}

---@param prototype_type string
---@param name string?
---@return string?
local function safe_get_created_mod(prototype_type, name)
    if not name then return nil end
    local key = prototype_type .. ":" .. name
    local cached = history_created_cache[key]
    if cached ~= nil then
        return cached ~= false and cached or nil
    end
    local ok, history = pcall(prototypes.get_history, prototype_type, name)
    local created = (ok and history and history.created) or false
    if not created and (prototype_type == "item" or prototype_type == "fluid") then
        local recipe = prototypes.recipe[name]
        if recipe then
            ok, history = pcall(prototypes.get_history, "recipe", name)
            created = (ok and history and history.created) or false
        else
            local filter_name = prototype_type == "item" and "has-product-item" or "has-product-fluid"
            local list = prototypes.get_recipe_filtered { { filter = filter_name, elem_filters = { { filter = "name", name = name } } } }
            for recipe_name in pairs(list) do
                local mod_name = safe_get_created_mod("recipe", recipe_name)
                if mod_name then
                    created = mod_name
                    break
                end
            end
        end
    end
    history_created_cache[key] = created
    return created ~= false and created or nil
end

---@type table<string, LuaTechnologyPrototype[]>?
local recipe_to_techs_cache

---@param base_name string?
---@return LuaTechnologyPrototype[]
local function get_technologies_for_recipe(base_name)
    if not base_name then return {} end
    if not recipe_to_techs_cache then
        recipe_to_techs_cache = {}
        for _, tech in pairs(prototypes.technology) do
            local effects = tech.effects
            if effects then
                for _, effect in pairs(effects) do
                    if effect.type == "unlock-recipe" and effect.recipe then
                        local list = recipe_to_techs_cache[effect.recipe]
                        if not list then
                            list = {}
                            recipe_to_techs_cache[effect.recipe] = list
                        end
                        table.insert(list, tech)
                    end
                end
            end
        end
    end
    return recipe_to_techs_cache[base_name] or {}
end

local refresh_recipe_picker

---@param player LuaPlayer
local function close_recipe_picker(player)
    local picker = player.gui.screen[recipe_picker_frame_name]
    if picker and picker.valid then
        picker.destroy()
    end
    local backdrop = player.gui.screen[recipe_picker_backdrop_name]
    if backdrop and backdrop.valid then
        backdrop.destroy()
    end
end

---@param button LuaGuiElement?
local function clear_choose_recipe_button(button)
    if not (button and button.valid) then return end
    button.sprite = nil
    button.elem_tooltip = nil
    button.tooltip = { np("choose_recipe_tooltip") }
    local tags = button.tags or {}
    tags.recipe_name = nil
    button.tags = tags
end

---@param g Graph
---@param flow LuaGuiElement
local function update_choose_filters(g, flow)
    local choose_item = flow.choose_item
    local choose_fluid = flow.choose_fluid

    local vars = g.player and tools.get_vars(g.player)
    local use_mods_filtering = vars and vars.use_mods_filtering
    local mods_filter = (vars and vars.mods_filter) or {}

    local function is_mod_allowed(prototype_type, name)
        if not use_mods_filtering then
            return true
        end
        local mod_name = safe_get_created_mod(prototype_type, name)
        return mod_name ~= nil and mods_filter[mod_name] == true
    end

    if not g.show_only_researched then
        if use_mods_filtering then
            if choose_item then
                local item_names = {}
                for iname, proto in pairs(prototypes.item) do
                    if (g.show_hidden or not proto.hidden) and is_mod_allowed("item", iname) then
                        table.insert(item_names, iname)
                    end
                end
                choose_item.elem_filters = name_or_empty_filter(item_names)
            end
            if choose_fluid then
                local fluid_names = {}
                for fname, proto in pairs(prototypes.fluid) do
                    if (g.show_hidden or not proto.hidden) and is_mod_allowed("fluid", fname) then
                        table.insert(fluid_names, fname)
                    end
                end
                choose_fluid.elem_filters = name_or_empty_filter(fluid_names)
            end
        else
            if choose_item then
                choose_item.elem_filters = nil
            end
            if choose_fluid then
                choose_fluid.elem_filters = nil
            end
        end
        if g.player and refresh_recipe_picker then
            refresh_recipe_picker(g.player)
        end
        return
    end

    local item_names = {}
    local fluid_names = {}
    local item_set = {}
    local fluid_set = {}

    ---@param products GProduct[]?
    local function collect_products(products)
        if not products then return end
        for _, gproduct in pairs(products) do
            local ptype, pname = string.match(gproduct.name, tools.signal_pattern)
            if pname == 'hyarion-geode-mining-drill' then
                log("Test")
            end
            if ptype == "item" and not item_set[pname] then
                local proto = prototypes.item[pname]
                if proto and (g.show_hidden or not proto.hidden) and is_mod_allowed("item", pname) then
                    item_set[pname] = true
                    table.insert(item_names, pname)
                end
            elseif ptype == "fluid" and not fluid_set[pname] then
                local proto = prototypes.fluid[pname]
                if proto and (g.show_hidden or not proto.hidden) and is_mod_allowed("fluid", pname) then
                    fluid_set[pname] = true
                    table.insert(fluid_names, pname)
                end
            end
        end
    end

    if g.visibility == commons.visibility_all then
        for name, grecipe in pairs(g.recipes) do
            if grecipe.enabled and not grecipe.is_product and not grecipe.derived_from then
                if g.show_hidden or not grecipe.hidden then
                    if prototypes.recipe[name] then
                        collect_products(grecipe.ingredients)
                        collect_products(grecipe.products)
                    end
                end
            end
        end
    else
        local excluded_categories = g.excluded_categories or {}
        local excluded_subgroups = g.excluded_subgroups or {}
        for name, recipe in pairs(g.player.force.recipes) do
            if recipe.enabled and not excluded_categories[recipe.categories[1]] and not excluded_subgroups[recipe.subgroup.name] then
                if g.show_hidden or not recipe.hidden then
                    if recipe.ingredients then
                        for _, ing in pairs(recipe.ingredients) do
                            local pname = ing.name
                            if ing.type == "item" and not item_set[pname] then
                                local proto = prototypes.item[pname]
                                if proto and (g.show_hidden or not proto.hidden) and is_mod_allowed("item", pname) then
                                    item_set[pname] = true
                                    table.insert(item_names, pname)
                                end
                            elseif ing.type == "fluid" and not fluid_set[pname] then
                                local proto = prototypes.fluid[pname]
                                if proto and (g.show_hidden or not proto.hidden) and is_mod_allowed("fluid", pname) then
                                    fluid_set[pname] = true
                                    table.insert(fluid_names, pname)
                                end
                            end
                        end
                    end
                    if recipe.products then
                        for _, prod in pairs(recipe.products) do
                            if prod.type ~= "research-progress" then
                                local pname = prod.name
                                if prod.type == "item" and not item_set[pname] then
                                    local proto = prototypes.item[pname]
                                    if proto and (g.show_hidden or not proto.hidden) and is_mod_allowed("item", pname) then
                                        item_set[pname] = true
                                        table.insert(item_names, pname)
                                    end
                                elseif prod.type == "fluid" and not fluid_set[pname] then
                                    local proto = prototypes.fluid[pname]
                                    if proto and (g.show_hidden or not proto.hidden) and is_mod_allowed("fluid", pname) then
                                        fluid_set[pname] = true
                                        table.insert(fluid_names, pname)
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    if choose_item then
        choose_item.elem_filters = name_or_empty_filter(item_names)
    end
    if choose_fluid then
        choose_fluid.elem_filters = name_or_empty_filter(fluid_names)
    end
    if g.player and refresh_recipe_picker then
        refresh_recipe_picker(g.player)
    end
end

---@param g Graph
---@param options RecipeSelectionOptions
function recipe_selection.open(g, options)
    local player = g.player
    local player_index = player.index

    if options.if_opened then
        if not player.gui.screen[recipe_selection_frame_name] then return end
    end

    if not options.nohistory then
        push_history(player, options.product, options.recipe, options.action)
    end
    g.rs_product = options.product
    g.rs_recipe = options.recipe
    local init_quality = (options.product and string.match(options.product.name, "/=/([^/]+)$")) or g.default_recipe_quality or "normal"
    tools.get_vars(player).rs_target_quality = init_quality

    recipe_selection.close(player_index)

    local product = options.product
    local product_title
    if (product) then
        product_title = gutils.get_product_name(player, product.name)
    else
        product_title = { np("search-title") }
    end

    ---@type Params.create_standard_panel
    local params                               = {
        panel_name           = recipe_selection_frame_name,
        title                = { np("title"), product_title },
        create_inner_frame   = true,
        close_button_name    = np("close"),
        close_button_tooltip = { np("close-tooltip") },
        is_draggable         = true,
        title_menu_func      = function(titleflow)
            local b = titleflow.add {
                type = "sprite-button",
                name = "backward",
                style = "frame_action_button",
                mouse_button_filter = { "left" },
                sprite = prefix .. "_backward-white",
                hovered_sprite = prefix .. "_backward-black"
            }
            tools.set_name_handler(b, np("backward"))
            local b = titleflow.add {
                type = "sprite-button",
                name = "forward",
                style = "frame_action_button",
                mouse_button_filter = { "left" },
                sprite = prefix .. "_forward-white",
                hovered_sprite = prefix .. "_forward-black"
            }
            tools.set_name_handler(b, np("forward"))
        end
    }
    local frame, inner_frame                   = tools.create_standard_panel(player, params)

    frame.style.minimal_width                  = 450
    inner_frame.style.horizontally_stretchable = true

    local flow1                                = inner_frame.add { type = "flow", direction = "horizontal" }

    local label                                = flow1.add { type = "label", caption = { np("choose_recipe") } }
    label.style.top_padding                    = 7
    local b                                    = flow1.add {
        type = "sprite-button",
        name = "choose_recipe",
        style = "slot_button",
        mouse_button_filter = { "left", "right" },
        tooltip = { np("choose_recipe_tooltip") }
    }
    b.style.size                               = 40
    tools.set_name_handler(b, np("choose_recipe"))

    local signal
    if (product) then
        signal = tools.sprite_to_signal(product.name)
    end
    label = flow1.add { type = "label", caption = { np("choose_item") } }
    label.style.top_padding = 7
    b = flow1.add { type = "choose-elem-button", elem_type = "item", name = "choose_item" }
    label.style.left_margin = 10
    flow1.style.bottom_margin = 10
    tools.set_name_handler(b, np("choose_item"))
    if signal and signal.type == "item" then
        b.elem_value = signal.name
    end

    label = flow1.add { type = "label", caption = { np("choose_fluid") } }
    label.style.top_padding = 7
    b = flow1.add { type = "choose-elem-button", elem_type = "fluid", name = "choose_fluid" }
    label.style.left_margin = 10
    flow1.style.bottom_margin = 10
    tools.set_name_handler(b, np("choose_fluid"))
    if signal and signal.type == "fluid" then
        b.elem_value = signal.name
    end

    update_choose_filters(g, flow1)

    local only_researched = flow1.add {
        type = "checkbox",
        name = "only_researched",
        caption = { np("only_researched") },
        state = not not g.show_only_researched }
    only_researched.style.left_margin = 10
    only_researched.style.top_margin = 10
    tools.set_name_handler(only_researched, np("only_researched"))

    local search_text_flow = inner_frame.add { type = "flow", direction = "horizontal" }
    local search_text = search_text_flow.add { type = "textfield", name = np("search_field"), clear_and_focus_on_right_click = true }
    search_text_flow.add { type = "button", caption = { np("search_button") }, name = np("search_button") }
    search_text_flow.style.bottom_margin = 10
    search_text.style.width = 100

    local action = options.action
    load_base(options)
    if not action and options.recipe then
        if options.product then
            if options.product.product_of[options.recipe.name] then
                action = action_consumer
            end
            if options.product.ingredient_of[options.recipe.name] then
                if action then
                    action = action_used_in_recipe
                else
                    action = action_producer
                end
            end
        end
    end
    action = action or action_used_in_recipe

    local action_list = {}
    local tooltip_list = { "" }
    for i = 1, 5 do
        table.insert(action_list, { np("action-" .. i) })
        table.insert(tooltip_list, { np("action-" .. i .. "-tooltip") })
    end
    local selector = search_text_flow.add { type = "drop-down", items = action_list, tooltip = tooltip_list, selected_index = action, name = np("action") }
    tools.set_name_handler(selector, np("action_in_list"))

    if script.active_mods["quality"] then
        local quality_items = {}
        local quality_names = {}
        local qselected = 1
        local current_q = tools.get_vars(player).rs_target_quality or g.default_recipe_quality or "normal"
        for _, q in pairs(prototypes.quality) do
            if not q.hidden then
                table.insert(quality_items, { "", "[img=quality." .. q.name .. "] ", q.localised_name })
                table.insert(quality_names, q.name)
                if q.name == current_q then
                    qselected = #quality_items
                end
            end
        end
        local qselector = search_text_flow.add { type = "drop-down", items = quality_items, selected_index = qselected, name = np("quality"), tooltip = { np("quality-tooltip") } }
        qselector.style.left_margin = 10
        tools.set_name_handler(qselector, np("quality_in_list"), { quality_names = quality_names })
    end

    b = search_text_flow.add { type = "button", tooltip = { np("select-all-tooltip") }, caption = { np("select-all") }, name = np("select-all") }

    local scroll = inner_frame.add { type = "scroll-pane", horizontal_scroll_policy = "always", vertical_scroll_policy = "always" }
    scroll.style.minimal_height = 200
    scroll.style.maximal_height = 600
    scroll.style.minimal_width = 500
    scroll.style.maximal_width = 900

    local recipe_table = scroll.add { type = "table", column_count = 2, draw_horizontal_lines = true, name = "recipe_table" };
    recipe_table.style.horizontally_stretchable = true

    local remaining_frame = frame.add {
        type = "frame",
        direction = "vertical",
        style = "inside_shallow_frame_with_padding"
    }
    local remaining_pane = remaining_frame.add { type = "table", column_count = 14, name = "remaining_pane" }
    remaining_pane.style.horizontally_stretchable = true
    remaining_pane.style.minimal_height = 30
    recipe_selection.display_remaining(g, remaining_pane)

    if not options.action then
        local recipes = load_initial_recipes(g, options)
        if recipes and table_size(recipes) > 0 then
            recipe_selection.display_recipes(player, recipes, recipe_table)
        end
    else
        recipe_selection.refresh(player)
    end

    if g.rs_location then
        frame.location = g.rs_location
    else
        frame.force_auto_center()
    end
end

local function do_search_text(player)
    local frame = player.gui.screen[recipe_selection_frame_name]
    if not frame then return end
    local textfield = tools.get_child(frame, np("search_field"))
    if not textfield then return end

    local g = gutils.get_graph(player)
    local dic = translations.get_all(player.index, "recipe_name")

    ---@type table<string, GRecipe>
    local recipes = {}
    local text = string.lower(textfield.text)
    if #text == 0 then return end

    if g.visibility == commons.visibility_all then
        for name, recipe in pairs(g.recipes) do
            local translation = dic[name]
            if not translation then
                translation = gutils.get_product_name(player, name)
            end
            if translation then
                translation = string.lower(translation)
                if string.find(translation, text) then
                    recipes[name] = recipe
                end
            end
        end
    else
        local excluded_categories = g.excluded_categories or {}
        local excluded_subgroups = g.excluded_subgroups or {}
        local target_q = tools.get_vars(player).rs_target_quality or g.default_recipe_quality or "normal"
        for name, recipe in pairs(player.force.recipes) do
            if not excluded_categories[recipe.categories[1]] and not excluded_subgroups[recipe.subgroup.name] then
                local translation = dic[name]
                if translation and string.find(string.lower(translation), text) then
                    local base_grecipe = graph.get_or_create_recipe(g, name, true)
                    if base_grecipe then
                        local target_name = name
                        if target_q ~= "normal" and not base_grecipe.virtual_type and not base_grecipe.is_product and gutils.has_item_ingredient(base_grecipe) then
                            target_name = name .. "/@/" .. target_q
                        end
                        local grecipe = (target_name == name) and base_grecipe or graph.get_or_create_recipe(g, target_name, true)
                        if grecipe then
                            recipes[target_name] = grecipe
                        end
                    end
                end
            end
        end
        for _, def in pairs(virtual_recipes.get_all(g.show_hidden)) do
            local loc = virtual_recipes.get_localised_name(player, {
                name = def.name,
                virtual_type = def.virtual_type,
                virtual_entity = def.virtual_entity,
                virtual_fluid = def.virtual_fluid
            } --[[@as GRecipe]])
            if type(loc) == "string" and string.find(string.lower(loc), text, 1, true) then
                local grecipe = graph.get_or_create_recipe(g, def.name, true)
                if grecipe then
                    recipes[def.name] = grecipe
                end
            end
        end
    end
    if g.show_only_researched then
        recipes = gutils.filter_enabled_recipe(recipes)
    else
        recipes = gutils.filter_non_product_recipe(recipes)
    end

    recipes = gutils.filter_candidate_recipes(recipes, g)
    recipe_selection.show_recipes(player, recipes)
end

---@param player LuaPlayer
---@param recipes GRecipe[]
function recipe_selection.show_recipes(player, recipes)
    local frame = player.gui.screen[recipe_selection_frame_name]
    if not frame then return end

    local recipe_table = tools.get_child(frame, "recipe_table")
    if not recipe_table then return end

    recipe_table.clear()
    recipe_selection.display_recipes(player, recipes, recipe_table)
end

tools.on_named_event(np("search_button"), defines.events.on_gui_click,
    function(e)
        local player = game.players[e.player_index]
        do_search_text(player)
    end
)

tools.on_event(defines.events.on_gui_confirmed, function(e)
    if e.element and e.element.valid and e.element.name == np("search_field") then
        local player = game.players[e.player_index]
        do_search_text(player)
    end
end)

tools.on_named_event(np("product_button"), defines.events.on_gui_click,
    function(e)
        local player = game.players[e.player_index]
        local element = e.element
        if element.valid then
            local product_name = element.tags.product_name
            local recipe_name = element.tags.recipe_name
            local g = gutils.get_graph(player)
            if g then
                local gproduct = g.products[product_name] or graph.get_or_create_product(g, product_name, false)
                local displayed = tools.get_vars(player).rs_displayed_recipes
                local grecipe = g.recipes[recipe_name] or (displayed and displayed[recipe_name])
                if not (e.button ~= defines.mouse_button_type.left or e.shift or e.control or e.alt) then
                    recipe_selection.open(g, { product = gproduct, recipe = grecipe })
                elseif not (e.button ~= defines.mouse_button_type.right or e.shift or e.control or e.alt) then
                    recipe_selection.open(g, { product = gproduct, action = action_used_in_recipe })
                elseif not (e.button ~= defines.mouse_button_type.left or e.shift or not e.control or e.alt) then
                    local signal = tools.id_to_signal(product_name)
                    if signal and signal.type == "item" then
                        gutils.craft(player, signal.name, 1)
                    end
                end
            end
        end
    end)

---@param player LuaPlayer
---@param selected_recipe_name string?
---@return {[string]:GRecipe}   @ all selected
---@return {[string]:GRecipe}   @ all invisible
local function set_recipes_to_selection(player, selected_recipe_name)
    local frame = player.gui.screen[recipe_selection_frame_name]
    if not frame then return {}, {} end
    local recipe_table = tools.get_child(frame, "recipe_table")
    local g = gutils.get_graph(player)

    local recipes = {}
    local not_visible = {}
    ---@cast recipe_table -nil
    for _, line in pairs(recipe_table.children) do
        local name = line.tags.recipe_name --[[@as string]]
        local cb = line[cb_name]
        if name and cb then
            if selected_recipe_name and name == selected_recipe_name then
                cb.state = true
            end
            local grecipe = g.recipes[name]
            if not grecipe and cb.state then
                grecipe = graph.get_or_create_recipe(g, name)
                local displayed = tools.get_vars(player).rs_displayed_recipes
                local disp = displayed and displayed[name]
                if grecipe and disp then
                    grecipe.i_temperatures = disp.i_temperatures
                    grecipe.p_temperatures = disp.p_temperatures
                end
            end
            if grecipe then
                if cb.state then
                    if grecipe.use_temperature then
                        recipes[name] = nil
                        grecipe = gutils.get_derived_recipe(g, grecipe, grecipe.i_temperatures, grecipe.p_temperatures)
                        name = grecipe.name
                    end
                    g.selection[name] = grecipe
                    recipes[name] = grecipe
                    local target_quality = tools.get_vars(player).rs_target_quality or g.default_recipe_quality or "normal"
                    if not grecipe.virtual_type and not grecipe.is_product and gutils.has_item_ingredient(grecipe) then
                        local current_q = (grecipe.production_config and grecipe.production_config.recipe_quality)
                            or (grecipe.machine and grecipe.machine.recipe_quality)
                            or g.default_recipe_quality
                            or "normal"
                        if current_q ~= target_quality then
                            if not grecipe.production_config then
                                grecipe.production_config = machinedb.get_default_config(g, grecipe.name, {})
                            end
                            if grecipe.production_config then
                                grecipe.production_config.recipe_quality = target_quality
                                local machine = production.compute_machine(g, grecipe, grecipe.production_config)
                                gutils.sync_recipe_quality_products(g, grecipe, machine)
                            end
                        end
                    end
                    if not grecipe.visible then
                        not_visible[name] = grecipe
                    end
                    if g.visibility == commons.visibility_layers then
                        grecipe.layer = g.current_layer
                    end
                else
                    if grecipe.use_temperature then
                        name = gutils.get_derived_name(grecipe.name, grecipe.i_temperatures, grecipe.p_temperatures)
                        grecipe = g.recipes[name]
                    end
                    if grecipe then
                        g.selection[name] = nil
                        grecipe.visible = nil
                    end
                end
            end
        end
    end
    return recipes, not_visible
end

---@param player LuaPlayer
---@param recipe_name  string?
---@param do_add boolean?
local function select_recipe(player, recipe_name, do_add)
    local g = gutils.get_graph(player)

    local _, not_visible = set_recipes_to_selection(player, do_add and recipe_name or nil)
    for _, grecipe in pairs(not_visible) do
        grecipe.visible = true
        graph.insert_recipe(g, grecipe)
    end
    graph.create_recipe_objects(g)
    if g.rs_recipe and g.rs_recipe.visible then
        gutils.select_current_recipe(g, g.rs_recipe)
    end
    graph.deferred_update(player, {
        selection_changed = true,
        do_layout = g.layout_on_selection,
        center_on_recipe = recipe_name,
        draw_target = true,
        no_recipe_selection_update = true
    })
end

tools.on_named_event(cb_name, defines.events.on_gui_checked_state_changed,
    function(e)
        local player = game.players[e.player_index]
        local recipe_name
        if e.element.state then
            recipe_name = e.element.tags.recipe_name --[[@as string]]
        end
        select_recipe(player, recipe_name)
    end)

---@param player_index integer|uint32
function recipe_selection.close(player_index)
    local player = game.players[player_index]
    close_recipe_picker(player)

    local frame = player.gui.screen[recipe_selection_frame_name]
    if frame then
        local g = gutils.get_graph(player)
        g.rs_location = frame.location
        frame.destroy()
    end
end

---@param g Graph
---@param remaining_pane LuaGuiElement
function recipe_selection.display_remaining(g, remaining_pane)
    remaining_pane.clear()
    local inputs = gutils.get_product_flow(g, g.selection)
    for _, gproduct in pairs(inputs) do
        if not gproduct.is_root then
            local b, type, name = gutils.create_product_button(remaining_pane, gproduct.name)
            b.style.size = general_button_size
            b.elem_tooltip = { type = type, name = name }
            b.tooltip = { np("remaining_tooltip") }
            tools.set_name_handler(b, np("remaining"), { product_name = gproduct.name })
        end
    end
end

---@param grecipe GRecipe
---@return string?
local function get_recipe_mod(grecipe)
    if grecipe.virtual_type then
        if grecipe.virtual_type == "spoil" then
            if grecipe.virtual_entity and prototypes.item[grecipe.virtual_entity] then
                return safe_get_created_mod("item", grecipe.virtual_entity)
            end
        elseif grecipe.virtual_type == "offshore-pump" then
            if grecipe.virtual_fluid and prototypes.fluid[grecipe.virtual_fluid] then
                return safe_get_created_mod("fluid", grecipe.virtual_fluid)
            elseif grecipe.virtual_entity and prototypes.entity[grecipe.virtual_entity] then
                return safe_get_created_mod("entity", grecipe.virtual_entity)
            elseif grecipe.virtual_entity and prototypes.tile[grecipe.virtual_entity] then
                return safe_get_created_mod("tile", grecipe.virtual_entity)
            end
        elseif grecipe.virtual_entity then
            if prototypes.entity[grecipe.virtual_entity] then
                return safe_get_created_mod("entity", grecipe.virtual_entity)
            elseif prototypes.item[grecipe.virtual_entity] then
                return safe_get_created_mod("item", grecipe.virtual_entity)
            elseif prototypes.tile[grecipe.virtual_entity] then
                return safe_get_created_mod("tile", grecipe.virtual_entity)
            end
        end
    else
        local base_name = gutils.get_recipe_base_name(grecipe.name)
        if base_name and prototypes.recipe[base_name] then
            return safe_get_created_mod("recipe", base_name)
        end
    end
    return nil
end

---@param player LuaPlayer
---@param recipes table<string, GRecipe>
---@param recipe_table LuaGuiElement
function recipe_selection.display_recipes(player, recipes, recipe_table)
    local player_index = player.index
    ---@cast player_index integer
    local g = gutils.get_graph(player)
    local vars = tools.get_vars(player)
    local displayed = {}
    vars.rs_displayed_recipes = displayed

    local use_mods_filtering = vars.use_mods_filtering
    local mods_filter = vars.mods_filter or {}

    ---@type {grecipe:GRecipe, recipe:LuaRecipePrototype?, localized:string}[]
    local sorted_list = {}
    for _, grecipe in pairs(recipes) do
        local recipe = gutils.get_recipe_prototype(grecipe.name)
        if (recipe and (not recipe.hidden)) or g.show_hidden or grecipe.virtual_type or grecipe.is_product then
            if use_mods_filtering and not grecipe.virtual_type then
                local mod_name = get_recipe_mod(grecipe)
                if not mod_name or not mods_filter[mod_name] then
                    goto skip_recipe
                end
            end
            displayed[grecipe.name] = grecipe
            if recipe then
                local localised = grecipe.virtual_type and gutils.get_recipe_name(player, grecipe)
                    or translations.get_recipe_name(player_index, grecipe.name)
                table.insert(sorted_list, { grecipe = grecipe, recipe = recipe, localised = localised })
            else
                table.insert(sorted_list, { grecipe = grecipe, localised = gutils.get_recipe_name(player, grecipe) })
            end
            ::skip_recipe::
        end
    end
    if #sorted_list == 0 then return end

    table.sort(sorted_list, function(r1, r2) return r1.localised < r2.localised end)

    local img_arrow = commons.prefix .. "_arrow"
    local current_surface = gutils.get_real_surface(player)
    local search_surface = (current_surface and current_surface.valid) and current_surface or nil
    local force = player.force --[[@as LuaForce]]
    local machine_available_cache = {}

    ---@param machine_name string
    ---@return boolean
    local function is_machine_available(machine_name)
        local cached = machine_available_cache[machine_name]
        if cached ~= nil then
            return cached
        end
        local avail = (not g.show_only_researched)
            or machinedb.is_machine_enabled(force, machine_name)
            or (search_surface ~= nil and search_surface.count_entities_filtered { name = machine_name, limit = 1 } > 0)
        machine_available_cache[machine_name] = avail
        return avail
    end

    for _, recipe_element in pairs(sorted_list) do
        local recipe_col1 = recipe_table.add { type = "flow", direction = "horizontal" }
        local recipe_name = recipe_element.grecipe.name
        recipe_col1.tags = { recipe_name = recipe_name }

        local recipe = recipe_element.recipe
        local grecipe = recipe_element.grecipe
        local target_quality = tools.get_vars(player).rs_target_quality or g.default_recipe_quality or "normal"
        local state = false
        if g.selection[recipe_name] then
            local grecipe_q = (grecipe.production_config and grecipe.production_config.recipe_quality)
                or (grecipe.machine and grecipe.machine.recipe_quality)
                or g.default_recipe_quality
                or "normal"
            if not gutils.has_item_ingredient(grecipe) then
                grecipe_q = "normal"
            end
            state = (grecipe_q == target_quality)
        end

        local cb = recipe_col1.add {
            type = "checkbox",
            state = state,
            name = cb_name,
            tags = { recipe_name = recipe_name }
        }
        cb.style.top_margin = 8
        cb.style.right_margin = 4

        local b = recipe_col1.add {
            type = "sprite-button",
            name = np("goto"),
            tooltip = { np("goto-tooltip") },
            mouse_button_filter = { "left" },
            sprite = commons.prefix .. "_arrow",
        }
        b.style.size = 18
        b.style.right_margin = 3
        b.style.top_margin = 6

        if recipe then
            local tooltip_builder = {}
            local start = true
            local i_table = {}
            local p_table = {}
            local machine = recipe_element.grecipe.machine
            if machine and not machine.count then machine = nil end

            if machine and machine.machine then
                local machine_label = translations.get_recipe_name(player_index, machine.machine.name)
                if machine.count > 0 then
                    table.insert(tooltip_builder, "[font=heading-2][color=#42ff4b]")
                    table.insert(tooltip_builder, tools.fround(machine.count) .. " x " .. (machine_label or machine.name))
                    table.insert(tooltip_builder, "[/color][/font]\n");
                else
                    table.insert(tooltip_builder, "[font=heading-2][color=red]")
                    table.insert(tooltip_builder, machine_label)
                    table.insert(tooltip_builder, "[/color][/font]\n");
                end
            end

            if machine and machine.count < 0 then
                table.insert(tooltip_builder, "[color=red]")
            else
                table.insert(tooltip_builder, "[color=cyan]")
            end


            for _, i in pairs(recipe.ingredients) do
                if start then
                    start = false
                else
                    table.insert(tooltip_builder, "\n")
                end
                local name, label
                if i.type == "item" then
                    name = "item/" .. i.name
                    label = translations.get_item_name(player_index, i.name)
                else
                    name = "fluid/" .. i.name
                    label = translations.get_fluid_name(player_index, i.name)
                end
                local amount
                if machine then
                    amount = tools.fround(production.get_ingredient_amount(machine, i) * machine.count)
                else
                    amount = i.amount
                end
                table.insert(tooltip_builder, "[img=" .. name .. "] " .. amount .. " x " .. label)
                table.insert(i_table, { name = name, tooltip = label, amount = amount })
            end
            table.insert(tooltip_builder, "\n           [img=" .. prefix .. "_down]\n")

            if not machine or machine.count >= 0 then
                table.insert(tooltip_builder, "[/color][color=orange]")
            end

            start = true
            for _, p in pairs(recipe.products) do
                local name
                local label
                if p.type == "item" then
                    name = "item/" .. p.name
                    label = translations.get_item_name(player_index, p.name)
                else
                    name = "fluid/" .. p.name
                    label = translations.get_fluid_name(player_index, p.name)
                end

                if start then
                    start = false
                else
                    table.insert(tooltip_builder, "\n")
                end
                local amount = ""
                if machine then
                    amount = tostring(tools.fround(production.get_product_amount(machine, p) * machine.count))
                else
                    if p.amount then
                        amount = tostring(p.amount + (p.extra_count_fraction or 0))
                    elseif p.amount_min and p.amount_max then
                        amount = tostring(p.amount_min + (p.extra_count_fraction or 0)) .. "-" .. tostring(p.amount_max + (p.extra_count_fraction or 0))
                    end
                    local probability = p.independent_probability or 1
                    local pmax = (p.shared_probability and (p.shared_probability.max - p.shared_probability.min)) or 1
                    probability = probability * pmax
                    if probability < 1 then
                        amount = amount .. "(" .. tostring(tools.fround(probability * 100)) .. "%)"
                    end
                end
                table.insert(tooltip_builder, "[img=" .. name .. "] " .. amount .. " x " .. label)
                table.insert(p_table, { name = name, tooltip = label, amount = amount })
            end
            table.insert(tooltip_builder, "[/color]")
            table.insert(tooltip_builder, "\n[img=" .. prefix .. "_sep]")

            local tooltip = { "", table.concat(tooltip_builder), "\n", { np("time") }, ":", tostring(recipe.energy), "s " }

            local raw_machines = gutils.filter_machines_by_surface(player, machinedb.get_machines_for_recipe(recipe_name))
            local machines = {}
            for _, m in pairs(raw_machines) do
                if is_machine_available(m.name) then
                    table.insert(machines, m)
                end
            end
            local has_machine = #machines > 0
            local is_authorized = gutils.is_authorized_on_surface(recipe, current_surface)

            local b_recipe
            if grecipe.virtual_type then
                if grecipe.products and #grecipe.products > 0 then
                    b_recipe = gutils.create_product_button(recipe_col1, grecipe.products[1].name)
                else
                    b_recipe = recipe_col1.add { type = "sprite-button", sprite = prefix .. "_recipe-symbol" }
                end
            else
                b_recipe = recipe_col1.add { type = "choose-elem-button", elem_type = "recipe", recipe = gutils.get_recipe_base_name(recipe_name) }
            end
            if not is_authorized or (not has_machine and grecipe.virtual_type ~= "spoilage") then
                b_recipe.style = commons.buttons.red
            else
                b_recipe.style = recipe_button_style
            end
            b_recipe.locked = true
            b_recipe.style.size = general_button_size
            tools.set_name_handler(b_recipe, np("recipe"), { recipe_name = recipe_name })

            local technologies = {}
            if not grecipe.virtual_type then
                technologies = get_technologies_for_recipe(gutils.get_recipe_base_name(recipe_name))
            end
            if #technologies > 0 then
                for _, tech in pairs(technologies) do
                    local b_tech = recipe_col1.add { type = "choose-elem-button", elem_type = "technology", technology = tech.name }
                    b_tech.locked = true
                    b_tech.style.size = general_button_size
                    b_tech.tooltip = { np("tech_tooltip") }
                    b_tech.elem_tooltip = { type = "technology", name = tech.name }

                    tools.set_name_handler(b_tech, np("technology"), { technology = tech.name })
                end
            end

            if has_machine then
                local machine_names = {}
                for _, machineinfo in pairs(machines) do
                    table.insert(machine_names, machineinfo.name)
                end
                local b_machine = recipe_col1.add {
                    type = "choose-elem-button",
                    elem_type = "entity",
                    elem_filters = { { filter = "name", name = machine_names } }
                }
                b_machine.style.size = general_button_size
                b_machine.elem_value = machines[1].name
                b_machine.elem_tooltip = { type = "entity", name = machines[1].name }
                -- b_machine.tooltip = { np("machine_tooltip") }
                b_machine.raise_hover_events = true

                tools.set_name_handler(b_machine, np("machine"), { recipe_name = recipe_name })
            end

            cb.tooltip = tooltip
            local lbl = recipe_col1.add {
                type = "label",
                tooltip = tooltip,
                caption = recipe_element.grecipe.enabled and recipe_element.localised
                    or ("[color=orange]" .. recipe_element.localised .. "[/color]"),
            }
            lbl.style.top_margin = 6
            lbl.style.minimal_width = 100
            local left_margin = 0
            if #technologies == 0 then
                left_margin = left_margin + general_button_size + 4
            end
            if not has_machine then
                left_margin = left_margin + general_button_size + 4
            end
            if left_margin > 0 then
                lbl.style.left_margin = left_margin
            end
            recipe_col1.tooltip = tooltip

            local recipe_col2 = recipe_table.add { type = "flow", direction = "horizontal", tooltip = tooltip }
            recipe_col2.style.left_margin = 10
            local ingredient_table = recipe_col2.add { type = "table", column_count = 5 }
            for index, def in pairs(i_table) do
                local b, type, name = gutils.create_product_button(ingredient_table, def.name)
                b.style = ingredient_button_style
                b.style.size = general_button_size
                b.style.margin = 0
                b.elem_tooltip = { type = type, name = name }
                b.tooltip = { np("ingredient_tooltip") }
                local qtlabel = b.add { type = "label", style = label_style_name, name = "label", ignored_by_interaction = true }
                qtlabel.caption = tostring(def.amount)
                tools.set_name_handler(b, np("product_button"),
                    { type = "ingredient", product_name = def.name, recipe_name = recipe_name, index = index })
            end
            local arrow = recipe_col2.add { type = "sprite", sprite = img_arrow, tooltip = tooltip }
            arrow.style.top_margin = 6
            local product_table = recipe_col2.add { type = "table", column_count = 5 }
            for index, def in pairs(p_table) do
                local b, type, name = gutils.create_product_button(product_table, def.name)
                b.style = product_button_style
                b.style.size = general_button_size
                b.style.margin = 0
                b.elem_tooltip = { type = type, name = name }
                b.tooltip = { np("production_tooltip") }
                local qtlabel = b.add { type = "label", style = label_style_name, name = "label", ignored_by_interaction = true }
                qtlabel.caption = tostring(def.amount)
                tools.set_name_handler(b, np("product_button"),
                    { type = "product", product_name = def.name, recipe_name = recipe_name, index = index })
            end
            recipe_col2.style.horizontally_stretchable = true

            if grecipe.use_temperature then
                local temperature_table = recipe_table.add { type = "table", column_count = 2 }

                if not grecipe.i_temperatures then grecipe.i_temperatures = {} end
                if not grecipe.p_temperatures then grecipe.p_temperatures = {} end

                for i_ingredient, i in pairs(recipe.ingredients) do
                    if i.minimum_temperature and i.maximum_temperature then
                        local temps = gutils.get_fluid_temperatures(i.name)
                        if temps then
                            local idx = tostring(i_ingredient)
                            local labels = { { np("temperature_default") } }
                            local values = { commons.default_temperature }
                            local tcurrent = grecipe.i_temperatures[idx]
                            local index = 1
                            local tdefault = i.minimum_temperature
                            local icurrent
                            if tcurrent == commons.default_temperature then
                                icurrent = 1
                            end
                            for t, _ in pairs(temps) do
                                if t >= i.minimum_temperature and t <= i.maximum_temperature then
                                    table.insert(values, t)
                                    table.insert(labels, { np("temperature_value"), tostring(t) })
                                    index = index + 1
                                    if tcurrent and t == tcurrent then
                                        icurrent = index
                                    elseif not icurrent and t == tdefault then
                                        icurrent = index
                                    end
                                end
                            end
                            icurrent = icurrent or 1
                            grecipe.i_temperatures[idx] = values[icurrent]
                            temperature_table.add { type = "label", caption = { np("temperature_in"), "[img=" .. i.type .. "." .. i.name .. "]" } }
                            local f = temperature_table.add { type = "drop-down", items = labels, selected_index = icurrent }
                            tools.set_name_handler(f, np("temperature_in"), { recipe = grecipe.name, ingredient = idx, values = values })
                        end
                    end
                end

                for i_product, p in pairs(recipe.products) do
                    if p.temperature then
                        local temps = gutils.get_fluid_temperatures(p.name)
                        if temps then
                            local idx = tostring(i_product)
                            local values = { commons.default_temperature }
                            local labels = { { np("temperature_default") } }
                            local tcurrent = grecipe.p_temperatures[idx]
                            local icurrent
                            local index = 1
                            local tdefault = p.temperature
                            if tcurrent == commons.default_temperature then
                                icurrent = 1
                            end
                            for t, _ in pairs(temps) do
                                if t <= tdefault then
                                    table.insert(values, t)
                                    table.insert(labels, { np("temperature_value"), tostring(t) })
                                    index = index + 1
                                    if tcurrent and tcurrent == t then
                                        icurrent = index
                                    elseif not icurrent and t == tdefault then
                                        icurrent = index
                                    end
                                end
                            end
                            icurrent = icurrent or 1
                            grecipe.p_temperatures[idx] = values[icurrent]
                            temperature_table.add { type = "label", caption = { np("temperature_out"), "[img=" .. p.type .. "." .. p.name .. "]" } }
                            local f = temperature_table.add { type = "drop-down", items = labels, selected_index = icurrent }
                            tools.set_name_handler(f, np("temperature_out"), { recipe = grecipe.name, product = idx, values = values })
                            f.style.bottom_margin = 10
                        end
                    end
                end

                local derived_name = gutils.get_derived_name(grecipe.name, grecipe.i_temperatures, grecipe.p_temperatures)
                if g.recipes[derived_name] and g.recipes[derived_name].visible then
                    cb.state = true
                end
                recipe_table.add { type = "empty-widget" }
            end
        else
            local b = gutils.create_product_button(recipe_col1, recipe_name)
            b.style.size = general_button_size

            local lbl = recipe_col1.add {
                type = "label",
                caption = recipe_element.localised,
            }
            lbl.style.top_margin = 6
            recipe_table.add { type = "label", caption = "" }
        end
    end
end

---@param player LuaPlayer
function recipe_selection.update_recipes(player)
    local g = gutils.get_graph(player)
    local frame = player.gui.screen[recipe_selection_frame_name]
    if not frame then return end

    local recipe_table = tools.get_child(frame, "recipe_table")
    if not recipe_table then return end

    local displayed = tools.get_vars(player).rs_displayed_recipes or {}
    local recipes = {}
    for _, line in pairs(recipe_table.children) do
        local recipe_name = line.tags.recipe_name --[[@as string]]
        local grecipe = g.recipes[recipe_name] or displayed[recipe_name]
        if grecipe then
            recipes[recipe_name] = grecipe
        end
    end
    recipe_table.clear()
    recipe_selection.display_recipes(player, recipes, recipe_table)
end

tools.on_gui_click(np("close"),
    ---@param e EventData.on_gui_click
    function(e)
        recipe_selection.close(e.player_index --[[@as integer]])
    end)

---@param g Graph
---@param grecipe GRecipe
---@param control boolean?
function recipe_selection.goto_recipe(g, grecipe, control)
    local position = gutils.get_recipe_position(g, grecipe)
    if not position then return end
    drawing.draw_target(g, grecipe)
    if control then
        gutils.teleport(g.player, position)
    else
        gutils.move_view(g.player, position)
    end
    gutils.refresh_machine_list(g, grecipe.name)
end

tools.on_gui_click(np("goto"),
    ---@param e EventData.on_gui_click
    function(e)
        local player = game.players[e.player_index]
        local line = e.element.parent
        ---@cast line -nil
        local recipe_name = line.tags.recipe_name
        local g = gutils.get_graph(player)

        local grecipe = gutils.get_instanced_recipe(g, recipe_name)
        if not grecipe then return end

        if not (e.shift or e.control or e.alt) then
            if player.surface == g.surface then
                recipe_selection.goto_recipe(g, grecipe, e.control)
            else
                gutils.show_machine(player, recipe_name, true)
                gutils.refresh_machine_list(g, recipe_name)
            end
        end
    end)


---@param def VirtualRecipeDef
---@return string?
local function get_virtual_recipe_mod(def)
    if def.virtual_type == "spoilage" then
        if def.virtual_entity and prototypes.item[def.virtual_entity] then
            return safe_get_created_mod("item", def.virtual_entity)
        end
    elseif def.virtual_type == "offshore-pump" then
        if def.virtual_entity and prototypes.fluid[def.virtual_entity] then
            return safe_get_created_mod("fluid", def.virtual_entity)
        end
    elseif def.virtual_entity then
        if prototypes.entity[def.virtual_entity] then
            return safe_get_created_mod("entity", def.virtual_entity)
        elseif prototypes.item[def.virtual_entity] then
            return safe_get_created_mod("item", def.virtual_entity)
        elseif prototypes.tile[def.virtual_entity] then
            return safe_get_created_mod("tile", def.virtual_entity)
        end
    end
    return nil
end

---@param def VirtualRecipeDef
---@return LuaGroup?, LuaGroup?, string
local function get_virtual_recipe_group(def)
    if def.products and #def.products > 0 then
        local p = def.products[1]
        local proto = (p.type == "item" and prototypes.item[p.name]) or (p.type == "fluid" and prototypes.fluid[p.name])
        if proto and proto.group and proto.subgroup then
            return proto.group, proto.subgroup, proto.order or def.name
        end
    end
    local fallback_group = prototypes.item_group["other"] or prototypes.item_group["production"]
    if not fallback_group then
        for _, grp in pairs(prototypes.item_group) do
            fallback_group = grp
            break
        end
    end
    local fallback_subgroup = prototypes.item_subgroup["other"]
    if not fallback_subgroup and fallback_group then
        for _, sub in pairs(fallback_group.subgroups) do
            fallback_subgroup = sub
            break
        end
    end
    return fallback_group, fallback_subgroup, def.name
end

---@param name string
---@param is_virtual boolean?
---@param def VirtualRecipeDef?
---@return string sprite, ElemID? elem_tooltip
local function get_picker_recipe_visual(name, is_virtual, def)
    local sprite = prefix .. "_recipe-symbol"
    local elem_tooltip = nil

    if is_virtual and def then
        if def.virtual_type == "offshore-pump" then
            sprite = "fluid/" .. def.virtual_entity
            elem_tooltip = { type = "fluid", name = def.virtual_entity }
        elseif def.virtual_type == "spoilage" then
            sprite = "item/" .. def.virtual_entity
            elem_tooltip = { type = "item", name = def.virtual_entity }
        elseif def.virtual_entity then
            sprite = "entity/" .. def.virtual_entity
            elem_tooltip = { type = "entity", name = def.virtual_entity }
        end
    else
        local base_name = gutils.get_recipe_base_name(name)
        sprite = "recipe/" .. base_name
        elem_tooltip = { type = "recipe", name = base_name }
    end

    if not helpers.is_valid_sprite_path(sprite) then
        if is_virtual and def and def.products and #def.products > 0 then
            local p = def.products[1]
            local alt = p.type .. "/" .. p.name
            if helpers.is_valid_sprite_path(alt) then
                sprite = alt
            else
                sprite = prefix .. "_recipe-symbol"
            end
        else
            sprite = prefix .. "_recipe-symbol"
        end
    end
    return sprite, elem_tooltip
end

---@param player LuaPlayer
---@param g Graph
---@param search_text string
---@return {group:LuaGroup, subgroups:{subgroup:LuaGroup, entries:table[]}[]}[]
local function collect_picker_groups(player, g, search_text)
    local player_index = player.index
    ---@cast player_index integer
    local vars = tools.get_vars(player)
    local use_mods_filtering = vars and vars.use_mods_filtering
    local mods_filter = (vars and vars.mods_filter) or {}
    local excluded_categories = g.excluded_categories or {}
    local excluded_subgroups = g.excluded_subgroups or {}
    local query = string.lower(search_text or "")

    local group_map = {}

    local function add_entry(group, subgroup, entry)
        if not group or not subgroup then return end
        local gbucket = group_map[group.name]
        if not gbucket then
            gbucket = { group = group, subgroups = {} }
            group_map[group.name] = gbucket
        end
        local sbucket = gbucket.subgroups[subgroup.name]
        if not sbucket then
            sbucket = { subgroup = subgroup, entries = {} }
            gbucket.subgroups[subgroup.name] = sbucket
        end
        table.insert(sbucket.entries, entry)
    end

    for name, recipe in pairs(player.force.recipes) do
        if (not g.show_only_researched or recipe.enabled)
            and (g.show_hidden or not recipe.hidden)
            and recipe.subgroup.name ~= "parameters"
            and not string.match(name, "^parameter%-")
            and not excluded_categories[recipe.categories[1]]
            and not excluded_subgroups[recipe.subgroup.name] then
            if use_mods_filtering then
                local mod_name = safe_get_created_mod("recipe", name)
                if not mod_name or not mods_filter[mod_name] then
                    goto skip_normal
                end
            end
            local loc = translations.get_recipe_name(player_index, name)
            local search_str = (type(loc) == "string" and loc ~= "") and loc or name
            if query == "" or string.find(string.lower(search_str), query, 1, true) then
                local sprite, elem_tooltip = get_picker_recipe_visual(name, false, nil)
                add_entry(recipe.group, recipe.subgroup, {
                    name = name,
                    order = recipe.order or name,
                    sprite = sprite,
                    elem_tooltip = elem_tooltip,
                    tooltip = recipe.localised_name,
                    is_virtual = false,
                    enabled = recipe.enabled
                })
            end
        end
        ::skip_normal::
    end

    for _, def in pairs(virtual_recipes.get_all(g.show_hidden)) do
        if use_mods_filtering then
            local mod_name = get_virtual_recipe_mod(def)
            if not mod_name or not mods_filter[mod_name] then
                goto skip_virtual
            end
        end
        local grp, sub, order = get_virtual_recipe_group(def)
        if grp and sub and sub.name ~= "parameters" and not string.match(def.name, "/parameter%-") and not excluded_subgroups[sub.name] then
            local loc = virtual_recipes.get_localised_name(player, {
                name = def.name,
                virtual_type = def.virtual_type,
                virtual_entity = def.virtual_entity,
                virtual_fluid = def.virtual_fluid
            } --[[@as GRecipe]])
            local search_str = (type(loc) == "string" and loc ~= "") and loc or (def.virtual_entity or def.name)
            if query == "" or string.find(string.lower(search_str), query, 1, true) then
                local sprite, elem_tooltip = get_picker_recipe_visual(def.name, true, def)
                add_entry(grp, sub, {
                    name = def.name,
                    order = order,
                    sprite = sprite,
                    elem_tooltip = elem_tooltip,
                    tooltip = loc,
                    is_virtual = true,
                    enabled = true
                })
            end
        end
        ::skip_virtual::
    end

    local sorted_groups = {}
    for _, gbucket in pairs(group_map) do
        local sorted_subgroups = {}
        for _, sbucket in pairs(gbucket.subgroups) do
            table.sort(sbucket.entries, function(a, b)
                if a.order == b.order then
                    return a.name < b.name
                end
                return a.order < b.order
            end)
            table.insert(sorted_subgroups, sbucket)
        end
        table.sort(sorted_subgroups, function(a, b)
            if a.subgroup.order == b.subgroup.order then
                return a.subgroup.name < b.subgroup.name
            end
            return a.subgroup.order < b.subgroup.order
        end)
        table.insert(sorted_groups, { group = gbucket.group, subgroups = sorted_subgroups })
    end
    table.sort(sorted_groups, function(a, b)
        if a.group.order == b.group.order then
            return a.group.name < b.group.name
        end
        return a.group.order < b.group.order
    end)

    return sorted_groups
end

---@param player LuaPlayer
---@param selected_group_name string?
refresh_recipe_picker = function(player, selected_group_name)
    local picker = player.gui.screen[recipe_picker_frame_name]
    if not (picker and picker.valid) then return end

    local g = gutils.get_graph(player)
    if not g then return end

    local search_field = tools.get_child(picker, np("recipe_picker_search"))
    local group_table = tools.get_child(picker, "recipe_picker_groups")
    local scroll = tools.get_child(picker, "recipe_picker_scroll")
    if not (group_table and scroll) then return end

    local search_text = (search_field and search_field.valid) and search_field.text or ""
    local groups = collect_picker_groups(player, g, search_text)

    local vars = tools.get_vars(player)
    local active_group_name = selected_group_name or vars.rs_picker_group
    local active_group = nil
    for _, gdata in ipairs(groups) do
        if gdata.group.name == active_group_name then
            active_group = gdata
            break
        end
    end
    if not active_group then
        active_group = groups[1]
    end
    vars.rs_picker_group = active_group and active_group.group.name or nil

    group_table.clear()
    for _, gdata in ipairs(groups) do
        local grp = gdata.group
        local gsprite = "item-group/" .. grp.name
        if not helpers.is_valid_sprite_path(gsprite) then
            gsprite = "utility/questionmark"
        end
        local is_selected = active_group and (grp.name == active_group.group.name)
        local gb = group_table.add {
            type = "sprite-button",
            sprite = gsprite,
            tooltip = grp.localised_name,
            style = is_selected and "flib_selected_slot_button_default" or "flib_slot_button_default",
            mouse_button_filter = { "left" }
        }
        gb.style.size = 64
        tools.set_name_handler(gb, np("recipe_picker_group"), { group_name = grp.name })
    end

    scroll.clear()
    if not active_group then
        scroll.add { type = "label", caption = { np("no_recipes_found") } }
        return
    end

    local grid_flow = scroll.add { type = "flow", direction = "vertical" }
    grid_flow.style.vertical_spacing = 2

    local columns = 10
    for _, sbucket in ipairs(active_group.subgroups) do
        local sub_table = grid_flow.add { type = "table", column_count = columns }
        sub_table.style.horizontal_spacing = 2
        sub_table.style.vertical_spacing = 2
        sub_table.style.bottom_margin = 0
        for _, entry in ipairs(sbucket.entries) do
            local rb = sub_table.add {
                type = "sprite-button",
                sprite = entry.sprite,
                style = entry.enabled and "flib_slot_button_default" or "flib_slot_button_red",
                mouse_button_filter = { "left" },
                elem_tooltip = entry.elem_tooltip,
                tooltip = entry.elem_tooltip and nil or entry.tooltip
            }
            rb.style.size = 40
            tools.set_name_handler(rb, np("recipe_picker_item"), {
                recipe_name = entry.name,
                sprite = entry.sprite,
                is_virtual = entry.is_virtual
            })
        end
        local remainder = #sbucket.entries % columns
        if remainder > 0 then
            for _ = 1, (columns - remainder) do
                local empty_slot = sub_table.add {
                    type = "sprite-button",
                    style = "flib_slot_button_default",
                    ignored_by_interaction = true
                }
                empty_slot.style.size = 40
            end
        end
    end
end

---@param player LuaPlayer
local function open_recipe_picker(player)
    if player.gui.screen[recipe_picker_frame_name] then
        close_recipe_picker(player)
        return
    end

    local backdrop = player.gui.screen.add {
        type = "empty-widget",
        name = recipe_picker_backdrop_name
    }
    backdrop.location = { 0, 0 }
    local res = player.display_resolution
    local scale = player.display_scale or 1
    backdrop.style.width = math.ceil(res.width / scale)
    backdrop.style.height = math.ceil(res.height / scale)
    tools.set_name_handler(backdrop, np("recipe_picker_backdrop"))

    ---@type Params.create_standard_panel
    local params = {
        panel_name = recipe_picker_frame_name,
        title = { np("choose_recipe_title") },
        create_inner_frame = true,
        close_button_name = np("recipe_picker_close"),
        close_button_tooltip = { np("close-tooltip") },
        is_draggable = true
    }
    local picker, inner = tools.create_standard_panel(player, params)
    picker.style.minimal_width = 440

    local search_flow = inner.add { type = "flow", direction = "horizontal" }
    search_flow.style.bottom_margin = 6
    search_flow.style.vertical_align = "center"
    search_flow.add { type = "label", caption = { np("search-text") } }
    local search_field = search_flow.add {
        type = "textfield",
        name = np("recipe_picker_search"),
        clear_and_focus_on_right_click = true
    }
    search_field.style.horizontally_stretchable = true
    search_field.style.left_margin = 6
    tools.set_name_handler(search_field, np("recipe_picker_search"))

    local group_panel = inner.add {
        type = "frame",
        style = "inside_deep_frame",
        direction = "vertical"
    }
    group_panel.style.horizontally_stretchable = true
    group_panel.style.padding = 4
    group_panel.style.bottom_margin = 6

    local group_table = group_panel.add { type = "table", column_count = 6, name = "recipe_picker_groups" }
    group_table.style.horizontal_spacing = 2
    group_table.style.vertical_spacing = 2

    local recipe_panel = inner.add {
        type = "frame",
        style = "inside_deep_frame",
        direction = "vertical"
    }
    recipe_panel.style.horizontally_stretchable = true
    recipe_panel.style.padding = 4

    local scroll = recipe_panel.add {
        type = "scroll-pane",
        name = "recipe_picker_scroll",
        horizontal_scroll_policy = "never",
        vertical_scroll_policy = "auto"
    }
    scroll.style.minimal_height = 240
    scroll.style.maximal_height = 400
    scroll.style.minimal_width = 416

    refresh_recipe_picker(player)

    local rs_frame = player.gui.screen[recipe_selection_frame_name]
    if rs_frame and rs_frame.valid and rs_frame.location then
        picker.location = { rs_frame.location.x + 20, rs_frame.location.y + 80 }
    else
        picker.force_auto_center()
    end
    search_field.focus()
end

tools.on_named_event(np("recipe_picker_backdrop"), defines.events.on_gui_click,
    ---@param e EventData.on_gui_click
    function(e)
        local player = game.players[e.player_index]
        close_recipe_picker(player)
    end)

tools.on_gui_click(np("recipe_picker_close"),
    ---@param e EventData.on_gui_click
    function(e)
        local player = game.players[e.player_index]
        close_recipe_picker(player)
    end)

tools.on_named_event(np("recipe_picker_search"), defines.events.on_gui_text_changed,
    ---@param e EventData.on_gui_text_changed
    function(e)
        local player = game.players[e.player_index]
        refresh_recipe_picker(player)
    end)

tools.on_named_event(np("recipe_picker_group"), defines.events.on_gui_click,
    ---@param e EventData.on_gui_click
    function(e)
        local player = game.players[e.player_index]
        local group_name = e.element.tags and e.element.tags.group_name --[[@as string?]]
        if group_name then
            refresh_recipe_picker(player, group_name)
        end
    end)

tools.on_named_event(np("recipe_picker_item"), defines.events.on_gui_click,
    ---@param e EventData.on_gui_click
    function(e)
        local player = game.players[e.player_index]
        local tags = e.element.tags
        local recipe_name = tags and tags.recipe_name --[[@as string?]]
        if not recipe_name then return end

        local frame = player.gui.screen[recipe_selection_frame_name]
        if frame and frame.valid then
            local choose_recipe = tools.get_child(frame, "choose_recipe")
            local choose_item = tools.get_child(frame, "choose_item")
            local choose_fluid = tools.get_child(frame, "choose_fluid")
            if choose_item then choose_item.elem_value = nil end
            if choose_fluid then choose_fluid.elem_value = nil end
            if choose_recipe and choose_recipe.valid then
                choose_recipe.sprite = tags.sprite --[[@as string?]]
                choose_recipe.elem_tooltip = e.element.elem_tooltip
                choose_recipe.tooltip = e.element.elem_tooltip and nil or e.element.tooltip
                local btn_tags = choose_recipe.tags or {}
                btn_tags.recipe_name = recipe_name
                choose_recipe.tags = btn_tags
            end
        end

        close_recipe_picker(player)

        local g = gutils.get_graph(player)
        local grecipe = graph.get_or_create_recipe(g, recipe_name, true)
        if grecipe then
            recipe_selection.show_recipes(player, { grecipe })
        else
            recipe_selection.show_recipes(player, {})
        end
    end)

tools.on_named_event(np("choose_recipe"), defines.events.on_gui_click,
    ---@param e EventData.on_gui_click
    function(e)
        local player = game.players[e.player_index]
        if not e.element.valid then return end

        if e.button == defines.mouse_button_type.right then
            clear_choose_recipe_button(e.element)
            close_recipe_picker(player)
            recipe_selection.show_recipes(player, {})
            return
        end

        if e.button == defines.mouse_button_type.left then
            open_recipe_picker(player)
        end
    end)

---@param player LuaPlayer
---@return integer
function recipe_selection.get_action(player)
    local frame = player.gui.screen[recipe_selection_frame_name]
    if not frame then
        return 1
    end
    local faction = tools.get_child(frame, np("action"))
    local action = faction and faction.selected_index or 1
    return action
end

---@param player LuaPlayer
---@param product_name string
---@param action integer?
function recipe_selection.process_query(player, product_name, action)
    local g = gutils.get_graph(player)

    local frame = player.gui.screen[recipe_selection_frame_name]
    if not frame then
        local gproduct = g.products[product_name] or { name = product_name, ingredient_of = {}, product_of = {} }
        recipe_selection.open(g, { product = gproduct })
        return
    end
    local recipes = {}

    if g.visibility == commons.visibility_all then
        local gproduct = g.products[product_name]
        if gproduct then
            if action == 1 then
                for _, grecipe in pairs(gproduct.ingredient_of) do
                    recipes[grecipe.name] = grecipe
                end
                for _, grecipe in pairs(gproduct.product_of) do
                    recipes[grecipe.name] = grecipe
                end
            elseif action == 2 then
                local target_products = { [product_name] = gproduct }
                local found_products = gutils.get_output_products(g)
                while (true) do
                    local _, product = next(target_products)
                    if not product then break end

                    local frecipe
                    for _, recipe in pairs(product.product_of) do
                        if not recipe.is_product then
                            frecipe = recipe
                            break
                        end
                    end

                    if not frecipe then
                        found_products[product.name] = product
                        target_products[product.name] = nil
                        goto skip
                    end

                    ---@cast frecipe -nil
                    if frecipe.is_product then
                        goto skip
                    end

                    recipes[frecipe.name] = frecipe
                    for _, p in pairs(frecipe.products) do
                        found_products[p.name] = p
                        target_products[p.name] = nil
                    end

                    for _, i in pairs(frecipe.ingredients) do
                        if not found_products[i.name] then
                            target_products[i.name] = i
                        end
                    end

                    ::skip::
                end
            elseif action == 3 then
                for k, v in pairs(gproduct.ingredient_of) do
                    recipes[k] = v
                end
            elseif action == 4 then
                for k, v in pairs(gproduct.product_of) do
                    recipes[k] = v
                end
            elseif action == 5 then
                for _, grecipe in pairs(gproduct.ingredient_of) do
                    if g.selection[grecipe.name] then
                        recipes[grecipe.name] = grecipe
                    end
                end
                for _, grecipe in pairs(gproduct.product_of) do
                    if g.selection[grecipe.name] then
                        recipes[grecipe.name] = grecipe
                    end
                end
            end
        end
        if (not action or action == 1 or action == 3 or action == 4) and graph.get_virtual_recipes_for_product then
            local vrecipes = graph.get_virtual_recipes_for_product(g, product_name, action or 1)
            for rname, grecipe in pairs(vrecipes) do
                if not recipes[rname] then
                    recipes[rname] = grecipe
                end
            end
        end
    else
        local gproduct = g.products[product_name]

        if action == 5 then
            if gproduct then
                for _, grecipe in pairs(gproduct.ingredient_of) do
                    if g.selection[grecipe.name] then
                        recipes[grecipe.name] = grecipe
                    end
                end
                for _, grecipe in pairs(gproduct.product_of) do
                    if g.selection[grecipe.name] then
                        recipes[grecipe.name] = grecipe
                    end
                end
            end
        else
            recipes = find_recipes_for_product(g, product_name, action or 1)
        end
    end
    if g.show_only_researched then
        recipes = gutils.filter_enabled_recipe(recipes)
    else
        recipes = gutils.filter_non_product_recipe(recipes)
    end
    recipes = gutils.filter_candidate_recipes(recipes, g)

    recipe_selection.show_recipes(player, recipes)
end

tools.on_named_event(np("choose_item"), defines.events.on_gui_elem_changed,
    ---@param e EventData.on_gui_click
    function(e)
        local player = game.players[e.player_index]
        if not e.element.valid then return end

        clear_choose_recipe_button(e.element.parent.choose_recipe)
        e.element.parent.choose_fluid.elem_value = nil

        local name = e.element.elem_value
        ---@cast name string
        if not name then
            recipe_selection.show_recipes(player, {})
            return
        end

        name = "item/" .. name
        local action = recipe_selection.get_action(player)
        push_history_with_names(player, nil, name, action)
        recipe_selection.process_query(player, name, action)
    end)

tools.on_named_event(np("choose_fluid"), defines.events.on_gui_elem_changed,
    ---@param e EventData.on_gui_click
    function(e)
        local player = game.players[e.player_index]
        if not e.element.valid then return end

        clear_choose_recipe_button(e.element.parent.choose_recipe)
        e.element.parent.choose_item.elem_value = nil

        local name = e.element.elem_value
        ---@cast name string
        if not name then
            recipe_selection.show_recipes(player, {})
            return
        end
        name = "fluid/" .. name
        local action = recipe_selection.get_action(player)
        push_history_with_names(player, nil, name, action)
        recipe_selection.process_query(player, name, action)
    end)

tools.on_gui_click(np("select-all"),
    ---@param e EventData.on_gui_click
    function(e)
        if not e.element.valid then return end
        local player = game.players[e.player_index]
        local frame = player.gui.screen[recipe_selection_frame_name]
        if not frame then return end
        local recipe_table = tools.get_child(frame, "recipe_table")
        local g = gutils.get_graph(player)

        ---@cast recipe_table -nil
        for _, line in pairs(recipe_table.children) do
            local name = line.tags.recipe_name --[[@as string]]
            local cb = line[cb_name]
            if name and cb then
                local grecipe = graph.get_or_create_recipe(g, name)
                if grecipe then
                    local was_selected = g.selection[name] ~= nil
                    g.selection[name] = grecipe
                    cb.state = true
                    if not was_selected then
                        local target_quality = tools.get_vars(player).rs_target_quality
                        if target_quality and target_quality ~= "normal" and not grecipe.virtual_type and not grecipe.is_product and gutils.has_item_ingredient(grecipe) then
                            if not grecipe.production_config then
                                grecipe.production_config = machinedb.get_default_config(g, grecipe.name, {})
                            end
                            if grecipe.production_config then
                                grecipe.production_config.recipe_quality = target_quality
                                local machine = production.compute_machine(g, grecipe, grecipe.production_config)
                                gutils.sync_recipe_quality_products(g, grecipe, machine)
                            end
                        end
                    end
                    if g.visibility == commons.visibility_layers then
                        grecipe.layer = g.current_layer
                    end
                end
            end
        end
        graph.deferred_update(player, { do_layout = true, center_on_graph = true, no_recipe_selection_update = true })
        tools.fire_user_event(commons.production_data_change_event, { g = g })
    end)

---@param player LuaPlayer
---@return string?
function recipe_selection.get_product_name(player)
    local frame = player.gui.screen[recipe_selection_frame_name]
    if not frame then return end

    local choose_item = tools.get_child(frame, "choose_item")
    local choose_fluid = tools.get_child(frame, "choose_fluid")

    if not choose_item or not choose_fluid then return end
    local item = choose_item.elem_value
    local fluid = choose_fluid.elem_value
    local name
    if item then
        name = "item/" .. item
        local tq = tools.get_vars(player).rs_target_quality
        if tq and tq ~= "normal" then
            name = name .. "/=/" .. tq
        end
    elseif fluid then
        name = "fluid/" .. fluid
    end
    return name
end

---@param player LuaPlayer
function recipe_selection.refresh(player)
    local name = recipe_selection.get_product_name(player)
    if not name then
        recipe_selection.show_recipes(player, {})
        return
    end
    local action = recipe_selection.get_action(player)
    recipe_selection.process_query(player, name, action)
end

tools.on_named_event(np("action_in_list"), defines.events.on_gui_selection_state_changed,
    ---@param e EventData.on_gui_selection_state_changed
    function(e)
        if not e.element.valid then return end
        local player = game.players[e.player_index]

        local product_name = recipe_selection.get_product_name(player)
        local action = recipe_selection.get_action(player)
        push_history_with_names(player, nil, product_name, action)
        recipe_selection.refresh(player)
    end)

tools.on_named_event(np("quality_in_list"), defines.events.on_gui_selection_state_changed,
    ---@param e EventData.on_gui_selection_state_changed
    function(e)
        if not e.element.valid then return end
        local player = game.players[e.player_index]
        local quality_names = e.element.tags.quality_names --[[@as string[]?]]
        if quality_names then
            tools.get_vars(player).rs_target_quality = quality_names[e.element.selected_index]
        end
        local product_name = recipe_selection.get_product_name(player)
        if product_name then
            recipe_selection.refresh(player)
        else
            local frame = player.gui.screen[recipe_selection_frame_name]
            local textfield = frame and tools.get_child(frame, np("search_field"))
            if textfield and #textfield.text > 0 then
                do_search_text(player)
            else
                recipe_selection.update_recipes(player)
            end
        end
    end)

tools.on_named_event(np("recipe"), defines.events.on_gui_click,
    ---@param e EventData.on_gui_click
    function(e)
        ---@type LuaPlayer
        local player = game.players[e.player_index]
        local recipe_name = e.element.tags.recipe_name --[[@as string]]

        local g = gutils.get_graph(player)
        if g and g.surface == player.surface then
            if not (e.shift or e.control or e.alt) then
                local grecipe = g.recipes[recipe_name] or (tools.get_vars(player).rs_displayed_recipes and tools.get_vars(player).rs_displayed_recipes[recipe_name])
                if not grecipe then return end
                if not grecipe.visible then
                    if not g.layout_on_selection then
                        gutils.set_cursor_stack(player, recipe_name)
                        recipe_selection.close(player.index)
                    elseif g.selection[recipe_name] then
                        if g.visibility == commons.visibility_layers then
                            if grecipe.layer ~= g.current_layer then
                                grecipe.layer = g.current_layer
                            end
                            graph.deferred_update(player, { do_layout = true })
                            tools.fire_user_event(commons.production_data_change_event, { g = g })
                        elseif grecipe.visible then
                            recipe_selection.show_recipes(player, grecipe)
                        end
                    else
                        select_recipe(player, recipe_name, true)
                    end
                else
                    recipe_selection.show_recipes(player, { grecipe })
                end
            end
        end
    end)

tools.on_named_event(np("backward"), defines.events.on_gui_click,
    ---@param e EventData.on_gui_click
    function(e)
        if not (e.button ~= defines.mouse_button_type.left or e.control or e.alt or e.shift) then
            backward_history(game.players[e.player_index])
        elseif not (e.button ~= defines.mouse_button_type.left or not e.control or e.alt or e.shift) then
            clear_history(game.players[e.player_index])
        end
    end)

tools.on_named_event(np("forward"), defines.events.on_gui_click,
    ---@param e EventData.on_gui_click
    function(e)
        if not (e.button ~= defines.mouse_button_type.left or e.control or e.alt or e.shift) then
            forward_history(game.players[e.player_index])
        end
    end)

tools.on_named_event(np("remaining"), defines.events.on_gui_click,
    ---@param e EventData.on_gui_click
    function(e)
        local player = game.players[e.player_index]
        local g = gutils.get_graph(player)
        local product_name = e.element.tags.product_name --[[@as string]]
        if not product_name then return end
        local gproduct = g.products[product_name]
        if not gproduct then return end
        recipe_selection.open(g, { product = gproduct, only_product = true, action = action_producer })
    end)


tools.register_user_event(commons.selection_change_event, function(data)
    ---@type Graph
    local g = data.g
    local player = g.player

    local frame = player.gui.screen[recipe_selection_frame_name]
    if not frame then return end

    local remaining_pane = tools.get_child(frame, "remaining_pane")
    if not remaining_pane then return end

    recipe_selection.display_remaining(g, remaining_pane)
end)

tools.register_user_event(commons.open_recipe_selection, function(data)
    ---@cast data RecipeSelectionOptions
    local g = data.g
    recipe_selection.open(g, data)
end)

tools.register_user_event(commons.query_product, function(data)
    local product_name = data.product_name
    local player = data.player
    local action = recipe_selection.get_action(player)
    recipe_selection.process_query(player, product_name, action)
end
)

drawing.open_recipe_selection = recipe_selection.open
graph.update_recipe_selection = recipe_selection.update_recipes

tools.on_named_event(np("only_researched"), defines.events.on_gui_checked_state_changed,
    ---@param e EventData.on_gui_checked_state_changed
    function(e)
        local player = game.players[e.player_index]
        local g = gutils.get_graph(player)
        if not g then return end

        g.show_only_researched = e.element.state
        update_choose_filters(g, e.element.parent)
        recipe_selection.refresh(player)
    end)

tools.on_named_event(np("technology"), defines.events.on_gui_click,
    ---@param e EventData.on_gui_click
    function(e)
        local player = game.players[e.player_index]
        local technology = e.element.tags.technology
        if not (e.shift or e.control or e.alt) then
            player.open_technology_gui(technology)
        end
    end)

tools.on_named_event(np("machine"), defines.events.on_gui_elem_changed,
    ---@param e EventData.on_gui_elem_changed
    function(e)
        local player = game.players[e.player_index]
        local selected = e.element.elem_value
        if selected then
            e.element.elem_tooltip = { type = "entity", name = selected }
        else
            e.element.elem_tooltip = nil
        end
    end)


tools.on_named_event(np("machine"), defines.events.on_gui_click,
    ---@param e EventData.on_gui_click
    function(e)
        local player = game.players[e.player_index]
        if e.control and not e.shift and not e.alt then
            local selected = e.element.elem_value
            if not selected then return end

            local bp_entity = {
                entity_number = 1,
                name = selected,
                position = { 0.5, 0.5 },
                recipe = e.element.tags.recipe_name,

            }
            local cursor_stack = player.cursor_stack
            if not cursor_stack then return end

            cursor_stack.clear()
            cursor_stack.set_stack { name = "blueprint", count = 1 }
            cursor_stack.set_blueprint_entities { bp_entity }
            player.cursor_stack_temporary = true
        end
    end)

tools.on_named_event(np("machine"), defines.events.on_gui_hover,
    ---@param e EventData.on_gui_hover
    function(e)
        local player = game.players[e.player_index]
        local machine_name = e.element.elem_value

        local machine
        if machine_name then
            machine = prototypes.entity[machine_name]
        end
        local parts = { "" }

        e.element.tooltip = { np("machine-tooltip"), "" }
        if machine then
            parts = gutils.create_machine_tooltip(player, machine)
            if #parts > 16 then
                local newparts = {}
                for i = 1, 16 do
                    table.insert(newparts, parts[i])
                end
                parts = newparts
            end
            e.element.tooltip = { np("machine-tooltip"), { "", machine.localised_name }, parts }
        end
    end)

---@param player LuaPlayer
---@param g Graph
---@param grecipe GRecipe
local function update_cb(player, g, grecipe)
    local derived_name = gutils.get_derived_name(grecipe.name, grecipe.i_temperatures, grecipe.p_temperatures)
    local frame = player.gui.screen[recipe_selection_frame_name]
    if not frame then return end

    local recipe_table = tools.get_child(frame, "recipe_table")

    ---@cast recipe_table -nil
    for _, line in pairs(recipe_table.children) do
        local recipe_name = line.tags.recipe_name --[[@as string]]
        if recipe_name == grecipe.name then
            local cb = line[cb_name]
            if cb then
                if g.recipes[derived_name] and g.recipes[derived_name].visible then
                    cb.state = true
                else
                    cb.state = false
                end
            end
            return
        end
    end
end

tools.on_named_event(np("temperature_in"), defines.events.on_gui_selection_state_changed,
    ---@param e EventData.on_gui_selection_state_changed
    function(e)
        local player = game.players[e.player_index]
        local element = e.element
        if not (element and element.valid) then return end

        local tags = element.tags
        local g = gutils.get_graph(player)
        local recipe_name = tags.recipe
        local grecipe = g.recipes[recipe_name] or (tools.get_vars(player).rs_displayed_recipes and tools.get_vars(player).rs_displayed_recipes[recipe_name])
        if not grecipe then return end

        local ingredient = tags.ingredient
        local values = tags.values
        if not grecipe.i_temperatures then
            grecipe.i_temperatures = {}
        end
        grecipe.i_temperatures[ingredient] = values[element.selected_index]

        update_cb(player, g, grecipe)
    end)

tools.on_named_event(np("temperature_out"), defines.events.on_gui_selection_state_changed,
    ---@param e EventData.on_gui_selection_state_changed
    function(e)
        local player = game.players[e.player_index]
        local element = e.element
        if not (element and element.valid) then return end

        local tags = element.tags
        local g = gutils.get_graph(player)
        local recipe_name = tags.recipe
        local grecipe = g.recipes[recipe_name] or (tools.get_vars(player).rs_displayed_recipes and tools.get_vars(player).rs_displayed_recipes[recipe_name])
        if not grecipe then return end

        local product = tags.product
        local values = tags.values
        if not grecipe.p_temperatures then
            grecipe.p_temperatures = {}
        end
        grecipe.p_temperatures[product] = values[element.selected_index]

        update_cb(player, g, grecipe)
    end)


tools.on_configuration_changed(
    function()
        for _, player in pairs(game.players) do
            tools.close_panel(player, recipe_selection_frame_name)
            tools.close_panel(player, recipe_picker_frame_name)
            tools.close_panel(player, recipe_picker_backdrop_name)
        end
    end)

return recipe_selection
