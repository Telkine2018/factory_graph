local luautil = require("__core__/lualib/util")

local commons = require("scripts.commons")
local colors = require("scripts.colors")
local tools = require("scripts.tools")
local translations = require("scripts.translations")
local gutils = require("scripts.gutils")
local drawing = require("scripts.drawing")
local graph = require("scripts.graph")

local recipe_selection = require("scripts.recipe_selection")
local production = require("scripts.production")
local msettings_panel = require("scripts.msettings_panel")

local product_panel = {}
local prefix = commons.prefix

local label_style_name = prefix .. "_count_label_bottom"
local label_style_top = prefix .. "_count_label_top"

local default_button_style = prefix .. "_button_default"
local default_button_label_style = prefix .. "_count_label_bottom"

local arrow_sprite_white = prefix .. "_arrow-white"
local arrow_sprite_green = prefix .. "_arrow-green"
local arrow_sprite_black = prefix .. "_arrow"

local math_precision = commons.math_precision
local abs = math.abs

local product_button_style = commons.buttons.product
local ingredient_button_style = commons.buttons.ingredient
local recipe_button_style = commons.buttons.recipe
local layer_button_style = commons.buttons.default
local active_layer_button_style = commons.buttons.green

local green_button = commons.buttons.green
local red_button = commons.buttons.red
local default_button = commons.buttons.default

local mini_size = 16
local mini_style = prefix .. "_mini_button"

local general_button_size = commons.general_button_size

local function np(name)
    return prefix .. "-product-panel." .. name
end

local goto_button_name = np("goto_button")
local layer_button_name = np("layer")
local product_panel_name = np("frame")
local input_qty_name = np("frame")
local location_name = np("location")
local min_name = np("mini")

local fround = tools.fround

---@param g Graph
local function get_production_title(g)
    if not g.production_failed or g.manual_mode then
        return { np("title") }
    elseif type(g.production_failed) == "string" then
        return { "", { np("failed-title") }, { np("failure_" .. g.production_failed) } }
    else
        return { "", { np("failed-title") }, g.production_failed }
    end
end

---@param player_index integer
function product_panel.create(player_index)
    local player = game.players[player_index]
    local g = gutils.get_graph(player)

    if not g then return end

    if (player.gui.screen[product_panel_name]) then
        product_panel.close(player)
        return
    end

    local vars = tools.get_vars(player)
    local is_mini = vars[min_name]

    ---@type Params.create_standard_panel
    local params = {
        panel_name           = product_panel_name,
        title                = get_production_title(g),
        is_draggable         = true,
        close_button_name    = np("close"),
        close_button_tooltip = { np("close_button_tooltip") },
        title_menu_func      = function(flow)
            local b

            b = flow.add {
                type = "sprite-button",
                tooltip = { np("manual_mode_tooltip") },
                sprite = "virtual-signal/signal-M",
                toggled = not not g.manual_mode,
                style = "frame_action_button"
            }
            tools.set_name_handler(b, np("manual_mode"))

            b = flow.add {
                type = "sprite-button",
                tooltip = { np("tag_used_tooltip") },
                sprite = "virtual-signal/signal-T",
                style = "frame_action_button"
            }
            tools.set_name_handler(b, np("tag_used"))

            b = flow.add {
                type = "sprite-button",
                tooltip = { np("unselect_tooltip") },
                sprite = "virtual-signal/signal-U",
                style = "frame_action_button"
            }
            tools.set_name_handler(b, np("unselect"))

            b = flow.add {
                type = "sprite-button",
                tooltip = { np("mini_tooltip") },
                name = "mini_maxi",
                style = "frame_action_button",
                mouse_button_filter = { "left" },
                sprite = not is_mini and commons.prefix .. "_mini_white" or commons.prefix .. "_maxi_white",
                hovered_sprite = not is_mini and commons.prefix .. "_mini_black" or commons.prefix .. "_maxi_black"
            }
            tools.set_name_handler(b, np("mini_maxi"))
        end
    }
    local frame = tools.create_standard_panel(player, params)
    frame.style.maximal_height = 800

    local inner_flow = frame.add { type = "flow", direction = "horizontal" }
    local product_frame = inner_flow.add {
        type = "frame",
        direction = "vertical",
        style = "inside_shallow_frame_with_padding",
        name = "product_frame"
    }
    product_frame.style.vertically_stretchable = true
    product_frame.style.horizontally_stretchable = true
    local scroll = product_frame.add { type = "scroll-pane", horizontal_scroll_policy = "never", name = "scroll-table" }
    scroll.style.horizontally_stretchable = true
    product_panel.create_product_tables(player)

    local machine_frame = inner_flow.add {
        type = "frame",
        direction = "vertical",
        style = "inside_shallow_frame_with_padding"
    }

    machine_frame.style.minimal_width = 200
    machine_frame.style.minimal_height = 400

    local tabbed_pane = machine_frame.add { type = "tabbed-pane", name = np("tabbed_pane") }
    tabbed_pane.style.vertically_stretchable = true
    tabbed_pane.style.horizontally_stretchable = true

    local setup_tab = tabbed_pane.add { type = "tab", caption = { np("setup") } }
    local summary_tab = tabbed_pane.add { type = "tab", caption = { np("summary") } }
    local error_tab = tabbed_pane.add { type = "tab", caption = { np("errors") } }
    local requirements_tab = tabbed_pane.add { type = "tab", caption = { np("requirements") } }

    local setup_flow = tabbed_pane.add { type = "flow", direction = "vertical", name = "setup_flow" }

    local summary_scroll = tabbed_pane.add { type = "scroll-pane", direction = "vertical",
        horizontal_scroll_policy = "never", vertical_scroll_policy = "auto" }
    summary_scroll.style.horizontally_stretchable = true
    summary_scroll.style.vertically_stretchable = true
    local summary_flow = summary_scroll.add { type = "flow", direction = "vertical", name = "summary_flow" }

    local error_scroll = tabbed_pane.add { type = "scroll-pane", direction = "vertical",
        horizontal_scroll_policy = "never", vertical_scroll_policy = "auto" }
    local error_panel = error_scroll.add { type = "flow", direction = "vertical", name = "error_panel" }
    error_panel.visible = false
    error_panel.style.vertically_stretchable = true
    error_panel.style.maximal_height = 600

    local requirements_panel = tabbed_pane.add { type = "flow", direction = "vertical", name = "requirements_panel" }

    tabbed_pane.add_tab(setup_tab, setup_flow)
    tabbed_pane.add_tab(summary_tab, summary_scroll)
    tabbed_pane.add_tab(error_tab, error_scroll)
    tabbed_pane.add_tab(requirements_tab, requirements_panel)

    local machine_scroll = setup_flow.add { type = "scroll-pane",
        horizontal_scroll_policy = "never", name = "machine_scroll", vertical_scroll_policy = "auto-and-reserve-space" }
    machine_scroll.add { type = "table", column_count = 1, name = "machine_container" }
    machine_scroll.style.horizontally_stretchable = true
    machine_scroll.style.vertically_stretchable = true

    summary_flow.add { type = "label", caption = "" }

    product_panel.update_machine_panel(g, setup_flow, summary_flow)

    local location = vars[location_name]
    if location then
        frame.location = location
    else
        frame.force_auto_center()
    end
    if is_mini then
        product_frame.visible = false
    end
end

local default_button_style = commons.prefix .. "_small_slot_button_default"
local selected_button_style = commons.prefix .. "_small_slot_button_green"

---@param player LuaPlayer
---@return {[string]:boolean}
function product_panel.get_scanned_recipes(player)
    local vars = tools.get_vars(player)

    ---@type {[string]:boolean}?
    local scanned_recipes = vars.scanned_recipes
    if not scanned_recipes then
        scanned_recipes = gutils.get_scanned_recipes(player)
        vars.scanned_recipes = scanned_recipes
    end
    return scanned_recipes
end

---Register commons.show_current_recipe event
---@param data any
tools.register_user_event(commons.refresh_machine_list, function(data)
    ---@type Graph
    local g = data.g
    if not g then return end
    local player = g.player
    local recipe_name = data.recipe_name --[[@as string]]

    local ppanel = player.gui.screen[product_panel_name]
    if not ppanel then return end

    local machine_container = tools.get_child(ppanel, "machine_container")
    if not machine_container then return end

    local scanned_recipes = product_panel.get_scanned_recipes(player)
    local visu
    for _, line in pairs(machine_container.children) do
        local recipe_row = line["recipe_row"]
        if recipe_row then
            local goto_button = recipe_row[goto_button_name]
            local layer_button = line[layer_button_name]

            local sprite = arrow_sprite_white
            local style = default_button_style
            local line_recipe_name = line.tags.recipe_name
            if recipe_name then
                if line_recipe_name == recipe_name then
                    sprite = arrow_sprite_green
                    visu = goto_button
                    style = selected_button_style
                end
                if goto_button.sprite ~= sprite then
                    goto_button.sprite = sprite
                end
                if goto_button.style.name ~= style then
                    goto_button.style = style
                end
                goto_button.style.size = 24
                goto_button.style.margin = 5
            end

            if layer_button then
                local layer_style = layer_button_style
                if scanned_recipes[gutils.get_recipe_base_name(line_recipe_name)] then
                    layer_style = active_layer_button_style
                end
                if layer_button.style.name ~= layer_style then
                    layer_button.style = layer_style
                end
                local grecipe           = g.recipes[line_recipe_name]
                layer_button.elem_value = tools.sprite_to_signal(grecipe.layer)
            end
        end
    end
    if visu then
        machine_container.parent.scroll_to_element(visu, "in-view")
    end
end)

---@param g Graph
---@param product_name string
---@param qtlabel LuaGuiElement
---@param toplabel LuaGuiElement
---@return number?
local function set_output_value(g, product_name, qtlabel, toplabel)
    ---@type any
    local value = g.iovalues[product_name]
    local caption
    local is_unlinked
    local mark = ""
    local toplabel_caption = ""
    if value == 0 then
        caption = "0"
    else
        is_unlinked = (value == true) or (g.relaxed_products and g.relaxed_products[product_name])
        if is_unlinked then
            value = nil
            mark = "*"
        end

        local input, output
        local is_computed
        local balanced
        local is_target
        local iovalue = g.iovalues[product_name]
        if not g.real_manual_mode and type(iovalue) == "number" then
            value = g.iovalues[product_name]
            is_target = true
        elseif not value or g.real_manual_mode then
            if g.product_outputs then
                output = (g.product_outputs and g.product_outputs[product_name]) or 0
                is_computed = true
                input = (g.product_inputs and g.product_inputs[product_name]) or 0

                value = output - input
                if math.abs(value) <= math_precision then
                    value = fround(output)
                    balanced = true
                else
                    value = fround(value)
                end
            end
        end

        if value and math.abs(value) > math_precision then
            value = fround(value)
            if is_target then
                caption = mark .. "[color=white]" .. luautil.format_number(value, true) .. "[/color]"
            elseif balanced then
                caption = mark .. "[color=blue]" .. luautil.format_number(value, true) .. "[/color]"
            elseif is_computed and value > 0 then
                caption = mark .. "[color=yellow]" .. luautil.format_number(value, true) .. "[/color]"
            elseif is_computed then
                caption = mark .. "[color=red]" .. luautil.format_number(-value, true) .. "[/color]"
            else
                caption = luautil.format_number(value, true)
            end
        elseif is_unlinked then
            caption = "*"
        end

        if not is_target and iovalue and type(iovalue) == "number" then
            toplabel_caption = "[color=white]" .. luautil.format_number(iovalue, true) .. "[/color]"
        end
    end
    toplabel.caption = toplabel_caption
    if caption then
        qtlabel.caption = caption
        return value
    else
        qtlabel.caption = ""
        return nil
    end
end

function product_panel.create_product_tables(player)
    local frame = player.gui.screen[product_panel_name]
    if not frame then return end

    local scroll = tools.get_child(frame, "scroll-table")
    if not scroll then return end

    scroll.clear()

    ---@param title LocalisedString?
    local function add_line(title)
        gutils.add_line(scroll, title)
    end

    local g = gutils.get_graph(player)
    local recipes = g.selection
    --[[
    if g.use_connected_recipes and not g.require_full_selection then
        recipes = gutils.get_connected_recipes(g, g.iovalues)
        if not next(recipes) then
            recipes = g.recipes
        end
    end
    --]]
    g.require_full_selection             = nil
    local inputs, outputs, intermediates = gutils.get_product_flow(g, recipes)

    local column_count                   = 3
    local column_width                   = 120
    local product_button_tooltip         = { np("product_button_tooltip") }

    ---@param products table<string, GProduct>
    ---@param table_name string
    function create_product_table(products, table_name)
        ---@type {product:GProduct, label:string}[]
        local list = {}
        for _, prod in pairs(products) do
            table.insert(list, { product = prod, label = gutils.get_product_name(player, prod.name) })
        end
        table.sort(list, function(e1, e2) return e1.label < e2.label end)

        local product_table = scroll.add { type = "table", column_count = column_count, name = table_name,
            style = prefix .. "_default_table", draw_vertical_lines = true }
        product_table.style.cell_padding = 0
        for _, product in pairs(list) do
            local product_name = product.product.name
            local pline = product_table.add { type = "flow", direction = "horizontal" }

            local b, _, _, temperature = gutils.create_product_button(pline, product_name, "product_button")
            b.raise_hover_events = true
            b.style.size = general_button_size
            tools.set_name_handler(b, np("product"), { product_name = product_name, label = product.label })

            local qtlabel = b.add { type = "label", style = label_style_name, name = "label", ignored_by_interaction = true }
            local toplabel = b.add { type = "label", style = label_style_top, name = "toplabel", ignored_by_interaction = true }
            local value = set_output_value(g, product_name, qtlabel, toplabel)

            b.style.vertical_align = "top"
            b.style.size = general_button_size

            local vinput = pline.add { type = "flow", direction = "vertical", name = "vinput" }

            ---@type any
            local label_value = product.label
            if temperature then
                label_value = { "", label_value, { np("temperature"), temperature } }
            end
            local label = vinput.add { type = "label", caption = label_value }

            if g.iovalues[product_name] then
                b.style = red_button
            elseif g.relaxed_products and g.relaxed_products[product_name] then
                b.style = green_button
            else
                value = value
                if value then
                    if value < 0 then
                        b.style = ingredient_button_style
                    else
                        b.style = product_button_style
                    end
                else
                    b.style = default_button
                end
            end
            b.style.size = general_button_size
            label.style.width = column_width
        end
    end

    add_line({ np("outputs") })
    create_product_table(outputs, "outputs")

    add_line({ np("inputs") })
    create_product_table(inputs, "inputs")

    add_line({ np("intermediates") })
    create_product_table(intermediates, "intermediates")
end

---@param g Graph
local function update_products(g)
    local player = g.player

    local frame = tools.get_panel(player, product_panel_name)
    if not frame then return end

    ---@param table_name string
    local function update_table(table_name)
        local product_table = tools.get_child(frame, table_name)
        if product_table then
            for _, line in pairs(product_table.children) do
                local b = line.product_button
                local product_name = b.tags.product_name --[[@as string]]
                local value = set_output_value(g, product_name, b.label, b.toplabel)
                if g.iovalues[product_name] then
                    b.style = red_button
                elseif g.relaxed_products and g.relaxed_products[product_name] then
                    b.style = green_button
                else
                    if value then
                        if value < 0 then
                            b.style = ingredient_button_style
                        else
                            b.style = product_button_style
                        end
                    else
                        b.style = default_button
                    end
                end
                b.style.size = general_button_size
            end
        end
    end
    local title = get_production_title(g)
    local ftitle = tools.get_child(frame, "title")
    if ftitle then
        ftitle.caption = title
    end

    update_table("inputs")
    update_table("outputs")
    update_table("intermediates")
end

---@param parent LuaGuiElement
local function get_vinput(parent)
    local vinput = tools.get_child(parent, "vinput")
    ---@cast vinput -nil

    if #vinput.children > 1 then
        while #vinput.children > 1 do vinput.children[2].destroy() end
        return nil
    end
    return vinput
end

tools.on_named_event(np("product"), defines.events.on_gui_click,
    ---@param e EventData.on_gui_click
    function(e)
        if e.alt then return end

        local player = game.players[e.player_index]
        local g = gutils.get_graph(player)

        if not e.element.valid then return end

        local product_name = e.element.tags.product_name --[[@as string]]
        if not product_name then return end

        if not (e.button ~= defines.mouse_button_type.right or e.control or e.shift) then
            recipe_selection.open(g, { product = g.products[product_name] })
        elseif not (e.button ~= defines.mouse_button_type.left or not e.control or e.shift) then
            get_vinput(e.element.parent)
            if g.iovalues[product_name] == true then
                g.iovalues[product_name] = nil
            else
                g.iovalues[product_name] = true
            end
        elseif not (e.button ~= defines.mouse_button_type.left or e.control or not e.shift) then
            for _, grecipe in pairs(g.selection) do
                for _, ingredient in pairs(grecipe.ingredients) do
                    if ingredient.name == product_name then
                        grecipe.layer = product_name
                        goto skip
                    end
                end
                for _, product in pairs(grecipe.products) do
                    if product.name == product_name then
                        grecipe.layer = product_name
                        goto skip
                    end
                end
                ::skip::
            end
            drawing.draw_layers(g)
            gutils.refresh_machine_list(g)
        elseif not (e.button ~= defines.mouse_button_type.left or e.control or e.shift) then
            local vinput = get_vinput(e.element.parent)
            if not vinput then return end
            local hinput = vinput.add { type = "flow", direction = "horizontal" }
            hinput.add { type = "label", caption = { np("product_qty") } }
            local input = hinput.add { type = "textfield",
                numeric = true, allow_negative = true, allow_decimal = true,
                name = np("qty") }
            tools.set_name_handler(input, np("qty"), { product_name = product_name })
            input.style.maximal_width = 80
            input.focus()
            local qty = g.iovalues[product_name]
            if type(qty) == "number" then
                input.text = tostring(qty)
            end
        end
        gutils.fire_production_data_change(g)
    end)

tools.on_named_event(np("product"), defines.events.on_gui_hover,
    ---@param e EventData.on_gui_hover
    function(e)
        if not e.element.valid then return end
        local player = game.players[e.player_index]
        local g = gutils.get_graph(player)

        local tags = e.element.tags
        local product_name = tags.product_name --[[@as string]]
        local gproduct = g.products[product_name]

        if not g.product_inputs then
            if gproduct.derived_from then
                local type, name, temperature = string.gmatch(product_name, "([^/]+)/([^/]+)/([^/]+)")()
                local product_info = "[img=" .. type .. "/" .. name .. "] "
                local product_label = tags.label .. " " .. tostring(temperature) .. " °C"
                e.element.tooltip = { np("product_button_tooltip2"), product_info, product_label }
            end
            return
        end

        local input = g.product_inputs[product_name] or 0
        local output = g.product_outputs[product_name] or 0
        output = fround(output)
        input = fround(input)

        ---@type LocalisedString
        local output_label = ""
        ---@type LocalisedString
        local input_label = ""
        ---@type LocalisedString
        local inventory_label = ""

        if math.abs(output) > math_precision or math.abs(input) > math_precision then
            if output ~= 0 then
                output_label = { np("product_produced"), tostring(output) }
            else
                output_label = { np("product_nl") }
            end

            if output ~= input then
                if input ~= 0 then
                    input_label = { np("product_consumed"), tostring(input) }
                end
            else
                input_label = { np("product_all_consumed") }
            end

            local char = product_panel.get_character(player)
            if char then
                local inv = char.get_main_inventory()
                local signal = tools.sprite_to_signal(product_name)
                if signal and signal.type == "item" and inv then
                    local count = inv.get_item_count(signal.name)
                    local need = math.abs(input)
                    if count > 0 and need > 0 then
                        inventory_label = { np("in_inventory"), tostring(count), tostring(math.floor(count / need)) }
                    end
                end
            end
        end

        local pline = {}
        local set = {}

        ---@param recipes any
        local function scan_list(recipes)
            for _, grecipe in pairs(recipes) do
                local machine = grecipe.machine
                if machine and machine.count and not set[grecipe.name] and machine.count ~= 0 then
                    set[grecipe.name] = true
                    table.insert(pline, "\n")
                    table.insert(pline, "[recipe=" .. gutils.get_recipe_base_name(grecipe.name) .. "] : ")

                    if machine.count > 0 then
                        table.insert(pline, "[color=cyan]")
                    else
                        table.insert(pline, "[color=red]")
                    end

                    for _, ingredient in pairs(machine.recipe.ingredients) do
                        local amount = production.get_ingredient_amount(machine, ingredient) * machine.count
                        table.insert(pline, fround(amount))
                        table.insert(pline, " x ")
                        table.insert(pline, " [" .. ingredient.type .. "=" .. ingredient.name .. "]")
                    end

                    if machine.count > 0 then
                        table.insert(pline, "[/color][color=orange]")
                    end

                    table.insert(pline, " [img=factory_graph_arrow-white] ")
                    for _, product in pairs(machine.recipe.products) do
                        local amount = production.get_product_amount(machine, product) * machine.count
                        table.insert(pline, fround(amount))
                        table.insert(pline, " x ")
                        table.insert(pline, " [" .. product.type .. "=" .. product.name .. "]")
                    end
                    table.insert(pline, "[/color]")
                end
            end
        end
        scan_list(gproduct.ingredient_of)
        scan_list(gproduct.product_of)

        local recipe_str = table.concat(pline)
        local product_info = "[img=" .. product_name .. "]"
        local product_label = tags.label
        if (gproduct.derived_from) then
            local type, name, temperature = string.gmatch(product_name, "([^/]+)/([^/]+)/([^/]+)")()
            product_info = "[img=" .. type .. "/" .. name .. "] "
            product_label = tags.label .. " " .. tostring(temperature) .. " °C"
        end
        e.element.tooltip = { np("product_button_tooltip"), product_info, product_label,
            output_label, input_label, inventory_label, recipe_str }
    end)

tools.on_named_event(np("qty"), defines.events.on_gui_text_changed,
    ---@param e EventData.on_gui_text_changed
    function(e)
        local player = game.players[e.player_index]
        local g = gutils.get_graph(player)
        local product_name = e.element.tags.product_name --[[@as string]]

        local text = e.element.text
        local value = nil
        if not g.product_outputs then
            g.product_outputs = {}
        end
        if #text > 0 then
            value = tonumber(text)
            g.iovalues[product_name] = value
            g.product_outputs[product_name] = value
        else
            g.iovalues[product_name] = nil
            g.product_outputs[product_name] = nil
        end
        gutils.fire_production_data_change(g)
    end)

function product_panel.close(player)
    local frame = player.gui.screen[product_panel_name]
    if not frame then return end

    local location = frame.location
    tools.get_vars(player)[location_name] = location
    frame.destroy()
end

tools.on_gui_click(np("close"), function(e)
    product_panel.close(game.players[e.player_index])
end)

tools.on_event(defines.events.on_gui_confirmed,
    ---@param e EventData.on_gui_confirmed
    function(e)
        if e.element.valid and e.element.name == np("qty") then
            e.element.parent.destroy()
        end
    end)

-- React to production computation
tools.register_user_event(commons.production_compute_event, function(data)
    ---@type Graph
    local g = data.g
    local player = g.player
    if data.structure_change then
        g.require_full_selection = true
    end

    if not player.gui.screen[product_panel_name] then return end

    if not g.selection or not next(g.selection) then
        product_panel.close(player)
        return
    end

    if not data.structure_change then
        update_products(g)
    else
        product_panel.close(player)
        product_panel.create(player.index)
    end
end)

local get_product_amount = production.get_product_amount

local function format_machine_count(count)
    local caption
    if not count then
        count = 0
    elseif count > 1000 then
        caption = string.format("%.0f", math.ceil(count))
    else
        caption = string.format("%.1f", math.ceil(count * 10) / 10)
    end
    return caption
end

---@param container LuaGuiElement
---@param machine ProductionMachine
---@param manual_mode boolean ?
---@param color_values  {[string]:number}?
---@param active boolean?
local function create_product_line(container, machine, manual_mode, color_values, active)
    local line1 = container.add { type = "flow", direction = "horizontal" }
    line1.style.minimal_height = 40
    line1.tags = { recipe_name = machine.grecipe.name }

    local count
    local grecipe = machine.grecipe
    if manual_mode then
        count = grecipe.mcount
    else
        count = machine.count
    end
    if not count or count < 0 then
        count = 0
    end

    local caption = format_machine_count(count)

    local b = line1.add {
        type = "choose-elem-button",
        elem_type = "entity-with-quality",
        style = green_button,
        tooltip = grecipe.virtual_type == "spoilage" and { np("spoilage-tooltip") } or { np("machine-tooltip"), "", "" },
        name = "machine"
    }
    b.style.size = general_button_size
    local machine_name = machine.machine and machine.machine.name or nil
    if machine_name then
        b.elem_value = { name = machine_name, quality = machine.machine_quality }
        b.elem_tooltip = { type = "entity", name = machine_name }
    end
    b.locked = true
    b.style.size = general_button_size
    tools.set_name_handler(b, np("machine"), { recipe_name = machine.grecipe.name })
    b.raise_hover_events = true
    if grecipe.virtual_type ~= "spoilage" then
        b.add { type = "label", style = default_button_label_style, caption = caption, ignored_by_interaction = true, name = "count" }
    end

    if manual_mode then
        local count_flow = line1.add { type = "flow", direction = "vertical" }
        count_flow.style = prefix .. "_flow"
        b = count_flow.add { type = "sprite-button", sprite = prefix .. "_plus", name = prefix .. "-plus",
            style = mini_style, tooltip = { np("inc_tooltip") } }
        b.style.size = mini_size
        tools.set_name_handler(b, np("inc_mcount"), { recipe_name = machine.grecipe.name })
        b = count_flow.add { type = "sprite-button", sprite = prefix .. "_minus", name = prefix .. "-minus",
            style = mini_style, tooltip = { np("dec_tooltip") } }
        b.style.size = mini_size
        tools.set_name_handler(b, np("dec_mcount"), { recipe_name = machine.grecipe.name })
    end

    local frecipe
    if grecipe.virtual_type and grecipe.products and #grecipe.products > 0 then
        frecipe = gutils.create_product_button(line1, grecipe.products[1].name)
        frecipe.style = recipe_button_style
    else
        local base_name = gutils.get_recipe_base_name(machine.name)
        frecipe = line1.add {
            type = "choose-elem-button",
            elem_type = "recipe",
            recipe = base_name,
            style = recipe_button_style
        }
        frecipe.elem_tooltip = { type = "recipe", name = base_name }
    end
    frecipe.style.right_margin = 5
    frecipe.locked = true
    frecipe.style.size = general_button_size
    frecipe.tooltip = { np("recipe_tooltip") }
    tools.set_name_handler(frecipe, np("recipe_detail"), { recipe_name = machine.name })

    local slayer = nil
    if grecipe.layer then
        slayer = tools.sprite_to_signal(grecipe.layer)
    end
    local flayer = line1.add {
        type = "choose-elem-button",
        elem_type = "signal",
        signal = slayer,
        style = layer_button_style,
        name = layer_button_name,
        tooltip = { np("layer-tooltip") }
    }
    flayer.style.right_margin = 5
    flayer.locked = true
    if active then
        flayer.style = active_layer_button_style
    end
    flayer.style.size = general_button_size

    -- tools.set_name_handler(frecipe, np("tag"), { recipe_name = machine.name })

    line = line1.add { type = "line", direction = "vertical" }
    line.style.left_margin = 5
    line.style.right_margin = 8

    local recipe_row = line1.add { type = "table", column_count = 7, name = "recipe_row" }

    for index, ingredient in pairs(machine.recipe.ingredients) do
        local type = ingredient.type
        local gingredient = grecipe.ingredients[index]
        local style = ingredient_button_style
        local iname = ingredient.name
        local ingredient_name = gingredient.name

        if color_values then
            local value = color_values[ingredient_name] or 0
            if value >= 0 then style = green_button else style = red_button end
        end

        if type == "item" and gingredient.quality and gingredient.quality ~= "normal" then
            b = recipe_row.add { type = "choose-elem-button",
                elem_type = "item-with-quality",
                style = style
            }
            b.elem_value = { name = iname, quality = gingredient.quality }
            b.elem_tooltip = { type = "item", name = iname, quality = gingredient.quality }
        else
            b = recipe_row.add { type = "choose-elem-button",
                elem_type = type,
                item = iname,
                fluid = ingredient.name,
                style = style
            }
            b.elem_tooltip = { type = type, name = iname }
        end

        local amount = ingredient.amount * machine.limited_craft_s * count
        amount = fround(amount)
        local s_amount = luautil.format_number(amount)

        b.style.size = general_button_size
        b.locked = true
        if gingredient.temperature then
            b.tooltip = { np("ingredient_tooltip_temperature"), tostring(gingredient.temperature), s_amount }
        else
            b.tooltip = { np("ingredient_tooltip"), s_amount }
        end

        tools.set_name_handler(b, np("open_product"), {
            recipe_name = machine.name,
            product_name = ingredient_name,
            action = commons.action_producer
        })

        b.add { type = "label", style = default_button_label_style,
            caption = s_amount, ignored_by_interaction = true }
    end

    -- local col2 = container.add { type = "flow", direction = "horizontal" }
    local b = recipe_row.add {
        type = "sprite-button",
        name = goto_button_name,
        tooltip = { np("goto-tooltip") },
        mouse_button_filter = { "left", "right" },
        sprite = arrow_sprite_white,
        hovered_sprite = arrow_sprite_black,
        tags = { recipe_name = machine.name }
    }
    b.style.size = 24
    b.style.margin = 5

    local player = game.players[line1.player_index]
    local g = gutils.get_graph(player)

    for index, product in pairs(machine.recipe.products) do
        local type = product.type
        local pname = product.name
        local gproduct = grecipe.products[index]
        local base_q = machine.recipe_quality or (g and g.default_recipe_quality) or "normal"

        local function add_product_btn(q_name, q_prod_name, amount_val)
            local style = product_button_style
            if color_values then
                local value = color_values[q_prod_name] or 0
                if value >= 0 then style = green_button else style = red_button end
            end
            local amt = fround(amount_val * count)
            local s_amount = luautil.format_number(amt)
            local pb
            if type == "item" and q_name and q_name ~= "normal" then
                pb = recipe_row.add { type = "choose-elem-button", elem_type = "item-with-quality", style = style }
                pb.elem_value = { name = pname, quality = q_name }
                pb.elem_tooltip = { type = "item", name = pname, quality = q_name }
            else
                pb = recipe_row.add { type = "choose-elem-button", elem_type = type, item = pname, fluid = product.name, style = style }
                pb.elem_tooltip = { type = type, name = pname }
            end
            pb.style.size = general_button_size
            pb.locked = true
            if gproduct.temperature then
                pb.tooltip = { np("production_tooltip_temperature"), tostring(gproduct.temperature), s_amount }
            else
                pb.tooltip = { np("production_tooltip"), s_amount }
            end
            tools.set_name_handler(pb, np("open_product"), { recipe_name = machine.name, product_name = q_prod_name, action = commons.action_consumer })
            pb.add { type = "label", style = default_button_label_style, caption = s_amount, ignored_by_interaction = true }
        end

        if type == "item" and not grecipe.quality_percent and ((machine.quality and machine.quality > 0) or base_q ~= "normal") then
            local base_amount = production.get_base_product_amount(machine, product)
            local dist = gutils.get_quality_distribution(player and player.force, base_q, machine.quality or 0)
            for _, entry in ipairs(dist) do
                local q_prod_name = (entry.quality == "normal") and ("item/" .. pname) or ("item/" .. pname .. "/=/" .. entry.quality)
                add_product_btn(entry.quality, q_prod_name, base_amount * entry.factor)
            end
        else
            add_product_btn(gproduct.quality, gproduct.name, get_product_amount(machine, product))
        end
    end
end
product_panel.create_product_line = create_product_line

---@param g Graph
---@param error_panel LuaGuiElement
function product_panel.update_error_panel(g, error_panel)
    ---@type ProductionMachine[]
    local failed_machines = {}
    for name in pairs(g.production_recipes_failed) do
        local machine = g.recipes[name].machine
        if machine then
            table.insert(failed_machines, machine)
        else
            table.insert(failed_machines, {
                name = name,
                grecipe = g.recipes[name],
                noshow_constraints = true
            })
        end
    end
    if #failed_machines == 0 then
        return
    end
    error_panel.add { type = "label", caption = { np("error_title") } }

    for _, machine in pairs(failed_machines) do
        local line = error_panel.add { type = "flow", direction = "horizontal" }

        local b
        if machine.grecipe and machine.grecipe.virtual_type and machine.grecipe.products and #machine.grecipe.products > 0 then
            b = gutils.create_product_button(line, machine.grecipe.products[1].name)
        else
            b = line.add { type = "choose-elem-button", elem_type = "recipe", recipe = gutils.get_recipe_base_name(machine.recipe and machine.recipe.name or machine.name) }
        end
        b.locked = true
        b.style.size = general_button_size
        tools.set_name_handler(b, np("recipe_detail"), { recipe_name = machine.name })

        local flow = line.add { type = "flow", direction = "vertical" }
        flow.add { type = "label", caption = { np("error_recipe_lanel"),
            gutils.get_recipe_name(game.players[error_panel.player_index], machine.grecipe) } }

        local line1 = flow.add { type = "flow", direction = "horizontal" }

        local current = machine.grecipe
        local recurs_set = {}
        while true do
            ---@param products GProduct[]
            ---@return integer, GProduct?
            local function unbound_count(products)
                local count = 0
                local found
                for _, gproduct in pairs(products) do
                    if g.bound_products and g.bound_products[gproduct.name] then
                        count = count + 1
                        found = gproduct
                    end
                    if count > 1 then
                        return count, nil
                    end
                end
                return count, found
            end
            local count_product = unbound_count(current.products)
            if count_product > 1 then break end

            local _, ingredient = unbound_count(current.ingredients)
            if not ingredient then break end

            local irecipes = {}
            for _, irecipe in pairs(ingredient.product_of) do
                if g.selection[irecipe.name] then
                    table.insert(irecipes, irecipe)
                end
            end

            if #irecipes ~= 1 then
                break
            end
            recurs_set[current.name] = true
            current = irecipes[1]
            if recurs_set[current.name] then
                break
            end
            if current == machine.grecipe then
                break
            end
        end

        if not machine.noshow_constraints then
            line1.add { type = "label", caption = { np("error_recipe_constraints") } }
            for _, product in pairs(current.products) do
                if not g.iovalues[product.name] then
                    local signal = tools.sprite_to_signal(product.name)
                    local b
                    ---@cast signal -nil
                    if signal.type == "item" then
                        b = line1.add { type = "choose-elem-button", elem_type = "item", item = signal.name }
                    else
                        b = line1.add { type = "choose-elem-button", elem_type = "fluid", fluid = signal.name }
                    end

                    b.style.size = general_button_size
                    local qtlabel = b.add { type = "label", style = label_style_name, name = "label", ignored_by_interaction = true }
                    local toplabel = b.add { type = "label", style = label_style_top, name = "toplabel", ignored_by_interaction = true }
                    set_output_value(g, product.name, qtlabel, toplabel)

                    tools.set_name_handler(b, np("error-unlock-product"), { product_name = product.name })
                    b.style.size = general_button_size
                    b.locked = true
                end
            end
        end
    end
end

---@param player LuaPlayer
---@return LuaEntity?
function product_panel.get_character(player)
    return gutils.get_character(player)
end

---@param player LuaPlayer
---@return LuaInventory?
---@return LuaLogisticNetwork?
---@return {[string]:integer}
local function get_inventories(player)
    local character = product_panel.get_character(player)

    ---@type LuaInventory?
    local inv
    ---@type LuaLogisticNetwork?
    local network

    if character then
        inv = character.get_main_inventory()
        network = character.surface.find_logistic_network_by_position(character.position, player.force_index)
    end
    local craft_queue = {}
    if player.controller_type == defines.controllers.character and player.crafting_queue_size > 0 then
        for _, c in pairs(player.crafting_queue) do
            local recipe = prototypes.recipe[c.recipe]
            if recipe then
                for _, p in pairs(recipe.products) do
                    if p.type == "item" then
                        local amount = p.amount
                        if not amount then
                            amount = ((p.amount_max >= p.amount_min and (p.amount_max + p.amount_min) / 2 or p.amount_min))
                        end
                        amount = amount + (p.extra_count_fraction or 0)
                        craft_queue[p.name] = (craft_queue[p.name] or 0) + amount * c.count
                    end
                end
            end
        end
    end
    return inv, network, craft_queue
end

---@param count integer
---@param in_inventory_count integer
---@param in_network_count integer
---@param crafted integer
local function get_summary_labels(count, in_inventory_count, in_network_count, crafted)
    local count_label = tostring(count)
    if count > in_inventory_count + in_network_count + crafted then
        count_label = "[color=red][font=default-bold]" .. count_label .. "[/font][/color]"
    elseif count > in_inventory_count + crafted then
        count_label = "[color=yellow][font=default-bold]" .. count_label .. "[/font][/color]"
    else
        count_label = "[color=green][font=default-bold]" .. count_label .. "[/font][/color]"
    end

    local inventory_count = tostring(in_inventory_count)
    if crafted > 0 then
        inventory_count = inventory_count .. " (" .. crafted .. ")"
    end

    return count_label, inventory_count
end


local get_machines = production.get_machines

---@param g Graph
---@param setup_flow LuaGuiElement
---@param summary_flow LuaGuiElement
function product_panel.update_machine_panel(g, setup_flow, summary_flow)
    local machine_scroll = setup_flow.machine_scroll
    local machine_container = machine_scroll.machine_container
    local player = g.player
    local vars = tools.get_vars(player)

    gutils.reset_scanned_recipes(player)

    machine_container.clear()
    if not g.selection then return end

    local error_panel = tools.get_child(setup_flow.parent, "error_panel")
    if error_panel then
        error_panel.clear()
    end

    if g.production_failed and not g.manual_mode then
        if error_panel and g.production_recipes_failed then
            error_panel.visible = true
            product_panel.update_error_panel(g, error_panel)
        end
    else
        if error_panel then
            error_panel.visible = false
        end
    end

    machine_scroll.visible = true
    summary_flow.visible = true

    ---@type ProductionMachine[]
    local machines = get_machines(g)
    local manual_mode = g.real_manual_mode

    if manual_mode then
        if not g.manual_mode then
            summary_flow.visible = false
        end
    end

    if g.visibility == commons.visibility_layers then
        local visible_layers = g.visible_layers or {}
        local new_machines = {}
        for _, machine in pairs(machines) do
            if machine.grecipe.layer and visible_layers[machine.grecipe.layer] then
                table.insert(new_machines, machine)
            end
        end
        machines = new_machines
    end

    local count_per_machine = {}
    local count_per_module = {}
    local color_values
    if manual_mode then
        local inputs = g.product_inputs or {}
        local outputs = g.product_outputs or {}
        color_values = {}
        for name, value in pairs(outputs) do
            local dif = value - (inputs[name] or 0);
            if math.abs(dif) <= math_precision then
                color_values[name] = 0
            else
                color_values[name] = dif
            end
        end
        for name, value in pairs(inputs) do
            if not color_values[name] then
                color_values[name] = -value
            end
        end
    end

    local scanned_recipes = product_panel.get_scanned_recipes(player)
    for _, machine in pairs(machines) do
        local active = scanned_recipes[gutils.get_recipe_base_name(machine.grecipe.name)]
        create_product_line(machine_container, machine, manual_mode, color_values, active)

        local count = math.ceil(machine.count or 0)
        if count > 0 and machine.machine then
            local machine_id = tools.signal_to_id { name = machine.machine.name, quality = machine.machine_quality }
            ---@cast machine_id -nil
            count_per_machine[machine_id] = (count_per_machine[machine_id] or 0) + count

            if machine.modules then
                for i = 1, #machine.modules do
                    local module = machine.modules[i]
                    local quality = machine.module_qualities[i]
                    local module_id = tools.signal_to_id { name = module.name, quality = quality }
                    ---@cast module_id -nil
                    count_per_module[module_id] = (count_per_module[module_id] or 0) + 1
                end
            end
        end
    end

    for i = 1, 5 do
        local empty = machine_container.add { type = "empty-widget" }
        empty.style.vertically_stretchable = true
    end

    summary_flow.clear()
    ---@type { key: string, energy: number }[]
    local energy_entries = {}
    if g.energy_by_category then
        for key, energy in pairs(g.energy_by_category) do
            if energy > 0 then
                table.insert(energy_entries, { key = key, energy = energy })
            end
        end
    end
    table.sort(energy_entries, function(a, b)
        if a.energy ~= b.energy then
            return a.energy > b.energy
        end
        return a.key < b.key
    end)

    if #energy_entries > 0 then
        local energy_table = summary_flow.add { type = "table", column_count = 4, style = prefix .. "_default_table", draw_vertical_lines = true }
        energy_table.style.horizontally_stretchable = true
        local energy_icon_size = 24
        local player_index = summary_flow.player_index

        for _, entry in pairs(energy_entries) do
            local key = entry.key
            ---@type string?
            local sprite
            ---@type LocalisedString
            local energy_label = key

            local item_name = string.match(key, "^item/(.+)$")
            local fluid_name = string.match(key, "^fluid/(.+)$")
            local burner_categories = string.match(key, "^burner/(.+)$")

            if item_name then
                local item_proto = prototypes.item[item_name]
                if item_proto then
                    sprite = "item/" .. item_name
                    local translated = translations.get_item_name(player_index, item_name)
                    energy_label = (translated and translated ~= "") and translated or item_proto.localised_name
                end
            elseif fluid_name then
                local fluid_proto = prototypes.fluid[fluid_name]
                if fluid_proto then
                    sprite = "fluid/" .. fluid_name
                    local translated = translations.get_fluid_name(player_index, fluid_name)
                    energy_label = (translated and translated ~= "") and translated or fluid_proto.localised_name
                end
            elseif burner_categories then
                ---@type LocalisedString[]
                local parts = {}
                for category in string.gmatch(burner_categories, "[^,]+") do
                    local cat_proto = prototypes.fuel_category[category]
                    table.insert(parts, cat_proto and cat_proto.localised_name or category)
                end
                if #parts == 1 then
                    energy_label = parts[1]
                elseif #parts > 1 then
                    ---@type LocalisedString[]
                    local combined = { "" }
                    for i, part in ipairs(parts) do
                        if i > 1 then
                            table.insert(combined, ", ")
                        end
                        table.insert(combined, part)
                    end
                    energy_label = combined
                end
            elseif key == "electric" then
                sprite = "utility/electricity_icon"
                energy_label = { np("energy_electric") }
            elseif key == "heat" then
                sprite = "utility/heat_icon"
                energy_label = { np("energy_heat") }
            elseif key == "fluid" then
                energy_label = { np("energy_fluid") }
            elseif key == "burner" then
                energy_label = { np("energy_burner") }
            elseif key == "void" then
                energy_label = { np("energy_void") }
            end

            if sprite and helpers.is_valid_sprite_path(sprite) then
                local icon = energy_table.add { type = "sprite", sprite = sprite, resize_to_sprite = false }
                icon.style.size = energy_icon_size
                icon.style.stretch_image_to_widget_size = true
            else
                local empty = energy_table.add { type = "empty-widget" }
                empty.style.size = energy_icon_size
            end

            local name_label = energy_table.add { type = "label", caption = energy_label }
            name_label.style.right_margin = 10

            local power_label = energy_table.add {
                type = "label",
                caption = "[color=cyan]" .. luautil.format_number(entry.energy, true) .. "W[/color]"
            }
            power_label.style.horizontal_align = "right"

            local usage_rate = (item_name or fluid_name) and g.energy_usage_per_s and g.energy_usage_per_s[key]
            if usage_rate and usage_rate > 0 then
                local rate_label = energy_table.add {
                    type = "label",
                    caption = luautil.format_number(fround(usage_rate), true) .. "/s"
                }
                rate_label.style.horizontal_align = "right"
                rate_label.style.left_margin = 10
            else
                energy_table.add { type = "empty-widget" }
            end
        end
    end

    summary_flow.add { type = "line" }
    local per_machine_table = summary_flow.add { type = "table", column_count = 5, style = prefix .. "_default_table", draw_vertical_lines = true }
    per_machine_table.style.horizontally_stretchable = true

    local inv, network, craft_queue = get_inventories(player)

    ---@class ProductPanel_Machines
    ---@field name string
    ---@field label string
    ---@field count integer
    ---@field quality string
    ---@field id string
    ---@field is_module boolean

    ---@type ProductPanel_Machines[]
    local sorted_table = {}

    local lwidth = 50

    per_machine_table.add { type = "empty-widget" }
    per_machine_table.add { type = "empty-widget" }

    local label                  = per_machine_table.add { type = "label", caption = { np("build-used") } }
    label.style.horizontal_align = "center"
    label.style.width            = lwidth

    label                        = per_machine_table.add { type = "label", caption = { np("build-inventory") } }
    label.style.horizontal_align = "center"
    label.style.width            = lwidth

    label                        = per_machine_table.add { type = "label", caption = { np("build-logistic") } }
    label.style.horizontal_align = "center"
    label.style.width            = lwidth

    for id, count in pairs(count_per_machine) do
        local smachine = tools.id_to_signal(id)
        ---@cast smachine -nil
        table.insert(sorted_table, {
            id = id,
            quality = smachine.quality,
            name = smachine.name,
            label = translations.get_entity_name(summary_flow.player_index, smachine.name),
            count = count
        })
    end

    for id, count in pairs(count_per_module) do
        local module = tools.id_to_signal(id)
        ---@cast module -nil
        table.insert(sorted_table, {
            id = id,
            quality = module.quality,
            name = module.name,
            label = translations.get_item_name(summary_flow.player_index, module.name),
            count = count,
            is_module = true
        })
    end

    table.sort(sorted_table, function(m1, m2) return m1.label < m2.label end)

    for _, m in pairs(sorted_table) do
        local name    = m.name
        local quality = m.quality
        local count   = m.count
        local proto   = prototypes.entity[name]
        local item
        if not m.is_module and proto and proto.items_to_place_this then
            item = proto.items_to_place_this[1].name
        else
            item = name
        end
        if item and prototypes.item[item] then
            local sitem              = { name = item, quality = quality }
            local crafted            = craft_queue[item] or 0
            local in_inventory_count = inv and inv.get_item_count(sitem) or 0
            local in_network_count   = network and network.get_item_count(sitem) or 0
            local b                  = per_machine_table.add {
                type = "choose-elem-button",
                elem_type = "item-with-quality",
                tooltip = { np("build-button-tooltip") } }
            b.elem_value             = sitem
            b.style.size             = general_button_size
            tools.set_name_handler(b, np("summary_machine"), {
                item = item,
                count = count,
                in_inventory_count = in_inventory_count,
                in_network_count = in_network_count,
                machine_name = name,
                quality = quality
            })
            b.locked                         = true
            b.raise_hover_events             = true
            local machine_label              = per_machine_table.add { type = "label", caption = m.label }
            machine_label.style.right_margin = 10

            local count_label, inv_label     = get_summary_labels(count, in_inventory_count, in_network_count, crafted)

            local label                      = per_machine_table.add {
                type = "label", caption = count_label, tooltip = { np("build-used-tooltip") } }
            label.style.horizontal_align     = "center"
            label.style.width                = lwidth

            label                            = per_machine_table.add {
                type = "label", caption = inv_label, tooltip = { np("build-inventory-tooltip") } }
            label.style.horizontal_align     = "center"
            label.style.width                = lwidth

            label                            = per_machine_table.add {
                type = "label", caption = tostring(in_network_count), tooltip = { np("build-logistic-tooltip") } }
            label.style.horizontal_align     = "center"
            label.style.width                = lwidth
        end
    end
end

---@param g Graph
local function update_machines(g)
    local player = g.player
    local frame = player.gui.screen[product_panel_name]
    if not frame then return end

    local setup_flow = tools.get_child(frame, "setup_flow")
    local summary_flow = tools.get_child(frame, "summary_flow")
    if setup_flow and summary_flow then
        product_panel.update_machine_panel(g, setup_flow, summary_flow)
    end
end

tools.on_event(defines.events.on_player_crafted_item,
    ---@param e EventData.on_player_crafted_item
    function(e)
        local player = game.players[e.player_index]
        local vars = tools.get_vars(player)
        if e.recipe and vars.current_craft_recipe == e.recipe.name then
            graph.deferred_update(player, { update_product_list = true })
        end
    end)

---@param player LuaPlayer
---@param item string
---@param count integer?
function product_panel.craft_machine(player, item, count)
    if string.find(player.surface.name, commons.surface_prefix_filter) then
        gutils.exit(player)
    end
    if not count then
        count = -1
    end
    local craft_count, craft_recipe = gutils.craft(player, item, count)
    if craft_count then
        local vars = tools.get_vars(player)
        vars.current_craft_recipe = craft_recipe
    end
end

local logistic_request_timeout = 60 * 60

---@param player LuaPlayer
---@param notcreate boolean?
---@return {[string]:LogisticRequest} ?
function product_panel.get_request_table(player, notcreate)
    local vars = tools.get_vars(player)
    local logistic_request_table = vars.logistic_request_table
    if not logistic_request_table then
        if notcreate then return nil end
        logistic_request_table = {}
        vars.logistic_request_table = logistic_request_table
    end
    return logistic_request_table
end

---@param player LuaPlayer
local function get_section(player, create)
    local point = player.get_requester_point()
    if not point then return end

    local section_name = "FactoryGraphRequest_" .. player.index
    local sections = point.sections
    local section
    for _, s in pairs(sections) do
        if s.group == section_name then
            section = s
        end
    end
    if section or not create then
        return section
    end
    section = point.add_section(section_name)
    return section
end

---@class LogisticRequest
---@field slot_index integer
---@field item string
---@field quality string
---@field total_count integer
---@field has_value boolean
---@field min integer?
---@field max integer?
---@field id string

---@param player LuaPlayer
---@param item string
---@param total_count integer
---@param quality string
function product_panel.request_items(player, item, total_count, quality)
    local request_table = product_panel.get_request_table(player)

    if not player.character then return end

    local section = get_section(player, true)
    if not section then return end

    local vars = tools.get_vars(player)
    vars.logistic_request_start = game.tick

    local id = tools.signal_to_id { name = item, quality = quality }
    ---@cast request_table -nil
    ---@cast id -nil
    local current = request_table[id]

    local has_quality = script.active_mods["quality"]
    if current then
        section.set_slot(current.slot_index,
            {
                value = {
                    name = item,
                    type = "item",
                    quality = has_quality and quality or "normal",
                    comparator = "="
                },
                min = total_count
            })
        return
    end

    local slot_index = section.filters_count + 1

    ---@type LogisticRequest
    local current = {
        item = item,
        total_count = total_count,
        slot_index = slot_index,
        min = total_count,
        max = total_count,
        quality = quality,
        id = id
    }
    request_table[id] = current
    section.set_slot(current.slot_index, {
        value = {
            name = item,
            type = "item",
            quality = has_quality and quality or "normal",
            comparator = "="
        },
        min = total_count,
        max = total_count
    })
end

tools.on_event(defines.events.on_player_main_inventory_changed,

    ---@param e EventData.on_player_main_inventory_changed
    function(e)
        if not e.player_index then return end
        ---@type LuaPlayer
        local player = game.players[e.player_index]
        local vars = tools.get_vars(player)

        local request_table = product_panel.get_request_table(player, true)
        if not request_table then return end

        local inv = player.character.get_main_inventory()
        if inv then
            local to_remove = {}
            for _, request in pairs(request_table) do
                local current_count = inv.get_item_count({ name = request.item, quality = request.quality })
                if current_count >= request.total_count then
                    to_remove[request.id] = request
                end
            end
            for id, _ in pairs(to_remove) do
                request_table[id] = nil
            end
            if not next(request_table) then
                vars.logistic_request_table = nil
                vars.logistic_request_start = nil

                local section = get_section(player, false)
                if section then
                    section.filters = {}
                    player.get_requester_point().remove_section(section.index)
                end

                graph.deferred_update(player, { update_product_list = true })
            end
        end
    end
)

tools.on_named_event(np("summary_machine"), defines.events.on_gui_click,
    ---@param e EventData.on_gui_click
    function(e)
        local item    = e.element.tags.item --[[@as string]]
        local quality = e.element.tags.quality --[[@as string]]
        local sitem   = { name = item, quality = quality }
        local player  = game.players[e.player_index]
        if e.alt then return end
        if not (e.button ~= defines.mouse_button_type.left or e.control or e.shift) then
            if quality == "normal" then return end
            product_panel.craft_machine(player, item)
        elseif not (e.button ~= defines.mouse_button_type.left or not e.control or e.shift) then
            if quality == "normal" then return end
            local count                        = e.element.tags.count --[[@as integer]]
            local inv, network, crafting_queue = get_inventories(player)

            local in_inventory_count           = inv and inv.get_item_count(sitem) or 0
            local in_network_count             = network and network.get_item_count(sitem) or 0
            local crafted                      = crafting_queue[item] or 0
            count                              = count - in_inventory_count - in_network_count - crafted
            if count > 0 then
                product_panel.craft_machine(player, item, count)
            end
        elseif not (e.button ~= defines.mouse_button_type.left or e.control or not e.shift) then
            local count              = e.element.tags.count --[[@as integer]]
            local inv, network       = get_inventories(player)
            local in_inventory_count = inv and inv.get_item_count(sitem) or 0
            local in_network_count   = network and network.get_item_count(sitem) or 0
            count                    = math.min(count - in_inventory_count, in_network_count) + in_inventory_count
            if count > 0 then
                product_panel.request_items(player, item, count, quality)
            end
        end
        graph.deferred_update(player, { update_product_list = true })
    end)


tools.on_named_event(np("summary_machine"), defines.events.on_gui_hover,
    ---@param e EventData.on_gui_hover
    function(e)
        if not e.element.valid then return end
        local player = game.players[e.player_index]
        local g = gutils.get_graph(player)

        local tags = e.element.tags
        local machine_name = tags.machine_name --[[@as string]]
        local count = tags.count --[[@as integer]]

        if not machine_name then return end

        local parts = { "" }
        local proto = prototypes.entity[machine_name]
        if proto then
            parts = gutils.create_machine_tooltip(player, proto, count)
            e.element.tooltip = { np("build-button-tooltip_hover"), parts }
        end
    end)

tools.on_named_event(np("recipe_detail"), defines.events.on_gui_click,
    ---@param e EventData.on_gui_click
    function(e)
        if e.alt then return end

        local element = e.element
        local player = game.players[e.player_index]
        if not element or not element.valid then return end

        if e.button == defines.mouse_button_type.left then
            if not (e.shift or e.control or e.alt) then
                local recipe_name = element.tags.recipe_name --[[@as string]]
                if not recipe_name then return end
                if not string.find(player.surface.name, commons.surface_prefix_filter) then
                    gutils.enter(player, recipe_name)
                else
                    gutils.move_to_recipe(player, recipe_name, e.control)
                    local g = gutils.get_graph(player)
                    drawing.draw_target(g, g.recipes[recipe_name])
                end
            elseif e.shift then
                local recipe_name = element.tags.recipe_name --[[@as string]]
                player.begin_crafting { recipe = recipe_name, count = 1 }
            end
        elseif e.button == defines.mouse_button_type.right then
            local recipe_name = element.tags.recipe_name --[[@as string]]
            local g = gutils.get_graph(player)
            recipe_selection.open(g, { recipe = g.recipes[recipe_name] })
        end
    end)

tools.on_named_event(np("open_product"), defines.events.on_gui_click,

    ---@param e EventData.on_gui_click
    function(e)
        if e.alt then return end

        local element = e.element
        local player = game.players[e.player_index]
        local g = gutils.get_graph(player)
        if not g then return end
        if not element or not element.valid then return end

        local recipe_name = element.tags.recipe_name --[[@as string]]
        local product_name = element.tags.product_name --[[@as string]]
        local action = element.tags.action --[[@as integer]]

        if not (e.button ~= defines.mouse_button_type.left or e.shift or e.control) then
            if not recipe_name or not product_name then return end
            local gproduct = g.products[product_name] or graph.get_or_create_product(g, product_name, false)
            recipe_selection.open(g, { product = gproduct, action = action })
        elseif not (e.button ~= defines.mouse_button_type.right or e.shift or e.control) then
            if not product_name then return end
            recipe_selection.open(g, { product = g.products[product_name], action = commons.action_used_in_recipe })
        end
    end)

tools.on_named_event(np("machine"), defines.events.on_gui_hover,
    ---@param e EventData.on_gui_hover
    function(e)
        local element = e.element
        if not element or not element.valid then return end

        local player = game.players[e.player_index]
        local g = gutils.get_graph(player)

        local recipe_name = element.tags.recipe_name --[[@as string]]
        if not recipe_name then return end

        local grecipe = g.recipes[recipe_name]
        if not grecipe then return end
        if grecipe.virtual_type == "spoilage" then
            e.element.tooltip = { np("spoilage-tooltip") }
            return
        end
        local machine = grecipe.machine

        local parts = { "" }
        if machine and machine.machine then
            -- local count = math.ceil(machine.count or 1)
            local count = -1
            parts = gutils.create_machine_tooltip(player, machine.machine, count)
        end

        if machine and machine.machine then
            if #parts > 16 then
                local newparts = {}
                for i = 1, 16 do
                    table.insert(newparts, parts[i])
                end
                parts = newparts
            end
            e.element.tooltip = { np("machine-tooltip"), { "", tools.fround(machine.count), " x ", machine.machine.localised_name }, parts }
        else
            e.element.tooltip = { np("machine-tooltip"), "", "" }
        end
    end)

tools.on_named_event(np("inc_mcount"), defines.events.on_gui_click,
    ---@param e EventData.on_gui_click
    function(e)
        local element = e.element
        if not element or not element.valid then return end

        local player = game.players[e.player_index]
        local g = gutils.get_graph(player)

        local recipe_name = element.tags.recipe_name --[[@as string]]
        if not recipe_name then return end

        local grecipe = g.recipes[recipe_name]
        local selected_machine = grecipe.machine
        if not selected_machine then return end
        if not (e.shift and e.control) then
            local mcount = selected_machine.grecipe.mcount
            if not mcount then
                mcount = 0
            end
            local add = 1
            if e.shift then
                add = 10
            elseif e.control then
                add = 0.1
            end
            mcount = math.floor(mcount / add) * add
            mcount = mcount + add
            selected_machine.grecipe.mcount = mcount
            local line = element.parent.parent
            if line ~= nil then
                line["machine"]["count"].caption = format_machine_count(mcount)
            end

            production.compute_products(g, nil, true)
            tools.fire_user_event(commons.production_compute_event, { g = g })
        else
            production.recompute_manual_all(g, recipe_name)
            tools.fire_user_event(commons.production_compute_event, { g = g })
        end
    end)

tools.on_named_event(np("dec_mcount"), defines.events.on_gui_click,
    ---@param e EventData.on_gui_click
    function(e)
        local element = e.element
        if not element or not element.valid then return end

        local player = game.players[e.player_index]
        local g = gutils.get_graph(player)

        local recipe_name = element.tags.recipe_name --[[@as string]]
        if not recipe_name then return end

        local grecipe = g.recipes[recipe_name]
        local machine = grecipe.machine
        if not machine then return end
        local mcount = machine.grecipe.mcount
        if not mcount then
            mcount = 0
        end

        if e.shift and e.control then
            mcount = 0
        else
            local add = 1
            if e.shift then
                add = 10
            elseif e.control then
                add = 0.1
            end
            mcount = math.floor(mcount / add) * add
            mcount = mcount - add
        end

        if mcount < 0 then mcount = 0 end
        machine.grecipe.mcount = mcount
        local line = element.parent.parent
        if line ~= nil then
            line["machine"]["count"].caption = format_machine_count(mcount)
        end
        production.compute_products(g, nil, true)
        tools.fire_user_event(commons.production_compute_event, { g = g })
    end)

tools.on_named_event(np("machine"), defines.events.on_gui_click,

    ---@param e EventData.on_gui_click
    function(e)
        if e.alt then return end

        local player = game.players[e.player_index]
        if e.button == defines.mouse_button_type.left then
            local element = e.element
            if not element or not element.valid then return end

            local g = gutils.get_graph(player)
            local recipe_name = element.tags.recipe_name --[[@as string]]
            if not recipe_name then return end
            local grecipe = g.recipes[recipe_name]

            if e.control then
                local machine = grecipe.machine
                if not machine then
                    local config = machinedb.get_default_config(g, recipe_name, {})
                    if not config then
                        return
                    end
                    machine = production.compute_machine(g, grecipe, config)
                end

                if not machine then return end
                if not machine.machine.items_to_place_this or #machine.machine.items_to_place_this == 0 then
                    return
                end

                if string.find(player.surface.name, commons.surface_prefix_filter) then
                    gutils.exit(player)
                end

                local recipe_quality = machine.recipe_quality
                if not script.active_mods["quality"] then
                    recipe_quality = nil
                end

                ---@cast machine -nil
                local bp_entity = {

                    entity_number = 1,
                    name = machine.machine.name,
                    quality = machine.machine_quality,
                    position = { 0.5, 0.5 },
                    recipe = gutils.get_recipe_base_name(recipe_name),
                    recipe_quality = recipe_quality
                }

                if machine.modules then
                    local item_map = {}
                    local index = 1
                    for _, module in pairs(machine.modules) do
                        local id = tools.signal_to_id({ name = module.name, quality = machine.module_qualities[index] })
                        ---@cast id -nil
                        item_map[id] = (item_map[id] or 0) + 1
                        index = index + 1
                    end
                    bp_entity.items = {}
                    local stack_index = 0
                    local module_inventory = defines.inventory.crafter_modules
                    if machine.machine.type == "furnace" then
                        module_inventory = defines.inventory.crafter_modules
                    end
                    for id, count in pairs(item_map) do
                        local smodule = tools.id_to_signal(id)
                        ---@cast smodule -nil
                        local bp_item = {
                            id = {
                                name = smodule.name,
                                quality = smodule.quality
                            },
                            items = {
                                in_inventory = {}
                            }
                        }
                        table.insert(bp_entity.items, bp_item)
                        for i = 1, count do
                            local module_item = {
                                inventory = module_inventory,
                                stack = stack_index,
                                count = 1
                            }
                            table.insert(bp_item.items.in_inventory, module_item)
                            stack_index = stack_index + 1
                        end
                    end
                end

                local cursor_stack = player.cursor_stack
                if not cursor_stack then return end

                cursor_stack.clear()
                cursor_stack.set_stack { name = "blueprint", count = 1 }
                cursor_stack.set_blueprint_entities { bp_entity }
                player.cursor_stack_temporary = true
            elseif e.shift then
                ---@type ProductionMachine
                local machine = grecipe.machine
                if not machine or not machine.machine then return end
                if machine.machine.items_to_place_this then
                    local item = machine.machine.items_to_place_this[1].name
                    product_panel.craft_machine(player, item)
                end
            else
                msettings_panel.create(e.player_index, grecipe)
            end
        elseif e.button == defines.mouse_button_type.right then
            if not (e.control or e.shift) then
                if string.find(player.surface.name, commons.surface_prefix_filter) then
                    gutils.exit(player)
                end
                local recipe_name = e.element.tags.recipe_name --[[@as string]]
                gutils.show_machine(player, recipe_name, true)
            end
        end
    end)

-- React to production computation
tools.register_user_event(commons.production_compute_event, function(data)
    if not data.structure_change then
        update_machines(data.g)
    end
end)

tools.on_event(defines.events.on_player_main_inventory_changed,
    ---@param e EventData.on_player_main_inventory_changed
    function(e)
        local player = game.players[e.player_index]
        local g = gutils.get_graph(player)
        if g then
            update_machines(g)
        end
    end)

tools.on_named_event(np("mini_maxi"), defines.events.on_gui_click,
    ---@param e EventData.on_gui_click
    function(e)
        local player = game.players[e.player_index]
        local frame = player.gui.screen[product_panel_name]
        if not frame then return end

        local vars = tools.get_vars(player)
        local is_mini = vars[min_name]

        product_frame = tools.get_child(frame, "product_frame")
        if not product_frame then return end

        if is_mini then
            product_frame.visible = true
        else
            product_frame.visible = false
        end

        local button = tools.get_child(frame, "mini_maxi")
        is_mini = not is_mini
        if button then
            button.sprite = not is_mini and commons.prefix .. "_mini_white" or commons.prefix .. "_maxi_white"
            button.hovered_sprite = not is_mini and commons.prefix .. "_mini_black" or commons.prefix .. "_maxi_black"
        end

        vars[min_name] = is_mini
    end
)

tools.on_named_event(np("error-unlock-product"), defines.events.on_gui_click,
    ---@param e EventData.on_gui_click
    function(e)
        local player = game.players[e.player_index]
        local frame = player.gui.screen[product_panel_name]
        if not frame then return end

        local g = gutils.get_graph(player)
        local product_name = e.element.tags.product_name --[[@as string]]

        if g.iovalues[product_name] == true then
            g.iovalues[product_name] = nil
        else
            g.iovalues[product_name] = true
        end
        gutils.fire_production_data_change(g)
    end)

tools.on_named_event(np("unselect"), defines.events.on_gui_click,
    ---@param e EventData.on_gui_click
    function(e)
        local player = game.players[e.player_index]
        local frame = player.gui.screen[product_panel_name]
        if not frame then return end

        local g = gutils.get_graph(player)
        for _, grecipe in pairs(g.recipes) do
            if not grecipe.machine or grecipe.machine.count == 0 then
                g.selection[grecipe.name] = nil
            end
        end
        graph.refresh(g.player)
        gutils.fire_selection_change(g)
    end)

tools.on_named_event(np("tag_used"), defines.events.on_gui_click,
    ---@param e EventData.on_gui_click
    function(e)
        local player = game.players[e.player_index]
        local frame = player.gui.screen[product_panel_name]
        if not frame then return end

        local g = gutils.get_graph(player)
        local layer = g.current_layer
        for _, grecipe in pairs(g.recipes) do
            if grecipe.machine and grecipe.machine.count > 0 then
                grecipe.layer = layer
            else
                grecipe.layer = nil
            end
        end
        graph.refresh(g.player, true)
        gutils.fire_selection_change(g)
        gutils.refresh_machine_list(g)
    end)


tools.on_named_event(np("manual_mode"), defines.events.on_gui_click,
    ---@param e EventData.on_gui_click
    function(e)
        local player = game.players[e.player_index]
        local frame = player.gui.screen[product_panel_name]
        if not frame then return end

        local g = gutils.get_graph(player)
        g.manual_mode = not g.manual_mode
        e.element.toggled = not not g.manual_mode
        if g.manual_mode then
            if not (e.control) and not (e.shift) then
                if table_size(g.iovalues) > 0 and not g.production_failed then
                    local machines = production.get_machines(g)
                    for _, machine in pairs(machines) do
                        machine.grecipe.mcount = machine.count
                    end
                end
            else
                local machines = production.get_machines(g)
                for _, machine in pairs(machines) do
                    machine.grecipe.mcount = 0
                end
                if e.shift then
                    g.iovalues = {}
                end
            end
        end
        tools.fire_user_event(commons.production_data_change_event, { g = g })
    end)

tools.on_gui_click(goto_button_name,
    ---@param e EventData.on_gui_click
    function(e)
        local player = game.players[e.player_index]
        local recipe_name = e.element.tags.recipe_name --[[@as string]]
        local g = gutils.get_graph(player)
        local recipe = g.recipes[recipe_name]
        if not recipe or not recipe.visible then
            return
        end

        if e.button == defines.mouse_button_type.left then
            if not e.shift then
                if g.surface == player.surface then
                    local position = gutils.get_recipe_position(g, recipe)
                    if not position then return end
                    drawing.draw_target(g, recipe)
                    if e.control then
                        gutils.teleport(player, position)
                    else
                        gutils.move_view(player, position)
                    end
                    -- product_panel.close(player)
                else
                    gutils.show_machine(player, recipe_name, true)
                end
            elseif e.shift and not e.control then
                if g.surface == player.surface then
                    gutils.exit(player)
                    gutils.show_machine(player, recipe_name, true)
                else
                    gutils.enter(player, recipe_name)
                end
            end
            if recipe_name then
                gutils.refresh_machine_list(g, recipe_name)
            end
        elseif e.button == defines.mouse_button_type.right then
            if not (e.shift or e.control or e.alt) then
                tools.fire_user_event(commons.open_recipe_selection, { g = g, recipe = g.recipes[recipe_name], player = player })
            end
        end
    end)

msettings_panel.create_product_line = create_product_line

tools.on_configuration_changed(
---@param data ConfigurationChangedData
    function(data)
        for _, player in pairs(game.players) do
            if (player.gui.screen[product_panel_name]) then
                product_panel.close(player)
            end
        end
    end)

tools.on_event(defines.events.on_gui_selected_tab_changed,
    ---@param e EventData.on_gui_selected_tab_changed
    function(e)
        if e.element.name ~= np("tabbed_pane") then return end

        local requirements_panel = tools.get_child(e.element, "requirements_panel")
        if not requirements_panel then return end

        if e.element.selected_tab_index ~= 4 then return end
        local player = game.players[e.player_index]
        local g = gutils.get_graph(player)


        requirements_panel.clear()
        local machines = get_machines(g)
        if not machines then return end

        ---@type {[string]:number}
        local machine_map = {}
        for _, machine in pairs(machines) do
            if machine.machine_quality == "normal" then
                local m = machine.machine
                local items = m.items_to_place_this
                if items and #items > 0 then
                    local item = items[1].name
                    machine_map[item] = (machine_map[item] or 0) + math.ceil(machine.count or 0)
                end
            end
        end

        local character = gutils.get_character(player)
        if not character then return end

        local missing, used = tools.find_missing_ingredients(character, machine_map);
        if not missing then return end

        for name, count in pairs(missing) do
            local label = gutils.get_product_name(player, "item/" .. name)
            local ptext = { np("machine_product_missing_tooltip"), count, label, "[item=" .. name .. "]" }
            requirements_panel.add { type = "label", caption = ptext }
        end
        for name, count in pairs(used) do
            local label = gutils.get_product_name(player, "item/" .. name)
            local ptext = { np("machine_product_tooltip"), count, label, "[item=" .. name .. "]" }
            requirements_panel.add { type = "label", caption = ptext }
        end
    end)

return product_panel
