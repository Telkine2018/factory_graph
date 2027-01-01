local commons = require("scripts.commons")
local tools = require("scripts.tools")
local translations = require("scripts.translations")
local graph = require("scripts.graph")
local gutils = require("scripts.gutils")
local colors = require("scripts.colors")
local machinedb = require("scripts.machinedb")
local production = require("scripts.production")

local prefix = commons.prefix

local settings_panel = {}

local function np(name)
    return prefix .. "-setting-panel." .. name
end

local settings_panel_name = np("frame ")
commons.settings_panel_name = settings_panel_name

local selected_style = "flib_slot_button_red"
local unselected_style = "flib_slot_button_default"

tools.add_panel_name(settings_panel_name)

---@param container LuaGuiElement
---@param machine_name string?
---@return LuaGuiElement
local function add_machine_button(container, machine_name)
    local filters = {
        { filter = "type",   type = "assembling-machine" },
        { filter = "type",   type = "furnace" },
        { filter = "hidden", mode = "and",               invert = true }
    }
    local b = container.add { type = "choose-elem-button", elem_type = "entity-with-quality", elem_filters = filters }
    local signal = tools.id_to_signal(machine_name)
    b.elem_value = signal
    tools.set_name_handler(b, np("preferred_machines"))
    return b
end

---@param container LuaGuiElement
---@param module_name string?
---@return LuaGuiElement
local function add_module_button(container, module_name)
    local filters = {
        { filter = "type",   type = "module" },
        { filter = "hidden", mode = "and",   invert = true }
    }
    local b = container.add { type = "choose-elem-button", elem_type = "item-with-quality", elem_filters = filters }
    local signal = tools.id_to_signal(module_name)
    b.elem_value = signal
    tools.set_name_handler(b, np("preferred_modules"))
    return b
end

---@param container LuaGuiElement
---@param fuel_name string?
---@return LuaGuiElement
local function add_fuel_button(container, fuel_name)
    local filters = {
        { filter = "fuel" },
        { filter = "hidden", mode = "and", invert = true }
    }
    local b = container.add { type = "choose-elem-button", elem_type = "item", elem_filters = filters }
    b.elem_value = fuel_name
    tools.set_name_handler(b, np("preferred_fuels"))
    return b
end

---@param g Graph
---@param pmachine_flow LuaGuiElement
local function set_machine_buttons(g, pmachine_flow)
    if g.preferred_machines then
        for _, machine_name in pairs(g.preferred_machines) do
            add_machine_button(pmachine_flow, machine_name)
        end
    end
    add_machine_button(pmachine_flow)
end

---@param g Graph
---@param pfuel_flow LuaGuiElement
local function set_fuel_buttons(g, pfuel_flow)
    if g.preferred_fuels then
        for _, fuel_name in pairs(g.preferred_fuels) do
            add_fuel_button(pfuel_flow, fuel_name)
        end
    end
    add_fuel_button(pfuel_flow)
end

---@param g Graph
---@param pmodule_flow LuaGuiElement
---@param modules string[]
local function set_module_buttons(g, pmodule_flow, modules)
    if modules then
        for _, name in pairs(modules) do
            add_module_button(pmodule_flow, name)
        end
    end
    add_module_button(pmodule_flow)
end

---@param player LuaPlayer
---@return string[]
local function create_list_pack(player)
    local labs = prototypes.get_entity_filtered{{filter="type", type="lab"}}
    local packeds = {}

    for _, lab in pairs(labs) do
        local inputs = lab.lab_inputs
        for _, item in pairs(inputs) do
            packeds[item] = true
        end
    end

    local pack_list = {}
    for pack, _ in pairs(packeds) do
        table.insert(pack_list, pack)
    end
    return pack_list
end

---@param container LuaGuiElement
---@param all_packs string[]
---@param pack_name string?
---@return LuaGuiElement
local function add_pack_button(container, all_packs, pack_name)
    
    if not all_packs then
        local player = game.players[container.player_index]
        all_packs = create_list_pack(player)
    end

    local filters = {
        { filter="name", name=all_packs}
    }
    local b = container.add { type = "choose-elem-button", elem_type = "item", elem_filters = filters }
    b.elem_value = pack_name
    tools.set_name_handler(b, np("lab_pack"))
    return b
end

---@param g Graph
---@param pack_flow LuaGuiElement
local function set_lab_packs(g, pack_flow)
    local all_packs = create_list_pack(g.player)
    if g.lab_packs then
        for _, pack in pairs(g.lab_packs) do
            add_pack_button(pack_flow, all_packs, pack)
        end
    end
    add_pack_button(pack_flow, all_packs)
end

---@param player LuaPlayer
---@return {[string]:boolean}
local function get_known_recipe_mods(player)
    local mod_has_planet = {}
    local mod_has_surface = {}
    if game and game.planets then
        for planet_name, planet in pairs(game.planets) do
            local ok, history = pcall(prototypes.get_history, "planet", planet_name)
            if not ok or not history then
                ok, history = pcall(prototypes.get_history, "space-location", planet_name)
            end
            if ok and history and history.created then
                local mod_name = history.created
                mod_has_planet[mod_name] = true
                if planet.surface and planet.surface.valid then
                    mod_has_surface[mod_name] = true
                end
            end
        end
    end

    local g = gutils.get_graph(player)
    local show_hidden = g and g.show_hidden
    local active_mods = {}
    for name, recipe in pairs(player.force.recipes) do
        if recipe.enabled and (show_hidden or not recipe.hidden) then
            local ok, history = pcall(prototypes.get_history, "recipe", name)
            if ok and history and history.created then
                local mod_name = history.created
                if not mod_has_planet[mod_name] or mod_has_surface[mod_name] then
                    active_mods[mod_name] = true
                end
            end
        end
    end
    return active_mods
end

---@param player_index integer
function settings_panel.create(player_index)
    local player = game.players[player_index]
    local g = gutils.get_graph(player)

    if not g then return end

    if (player.gui.screen[settings_panel_name]) then
        settings_panel.close(player)
        return
    end

    ---@type Params.create_standard_panel
    local params = {
        panel_name           = settings_panel_name,
        title                = { np("title") },
        is_draggable         = true,
        close_button_name    = np("close"),
        close_button_tooltip = { np("close_button_tooltip") },
        create_inner_frame   = true
    }
    local frame, inner_frame = tools.create_standard_panel(player, params)
    local vars = tools.get_vars(player)

    local tabbed_pane = inner_frame.add { type = "tabbed-pane", name = np("tabbed_pane") }
    tabbed_pane.style.vertically_stretchable = true
    tabbed_pane.style.horizontally_stretchable = true

    local general_tab = tabbed_pane.add { type = "tab", caption = { np("general_tab") } }
    local production_tab = tabbed_pane.add { type = "tab", caption = { np("production_tab") } }
    local mods_tab = tabbed_pane.add { type = "tab", caption = { np("mods_tab") } }

    local general_table = tabbed_pane.add { type = "table", column_count = 2, name = "general_table" }
    local production_table = tabbed_pane.add { type = "table", column_count = 2, name = "production_table" }
    local mods_flow = tabbed_pane.add { type = "flow", direction = "vertical", name = "mods_flow" }

    tabbed_pane.add_tab(general_tab, general_table)
    tabbed_pane.add_tab(production_tab, production_table)
    tabbed_pane.add_tab(mods_tab, mods_flow)

    local tab_index = vars.settings_tab_index or 1
    if tab_index < 1 or tab_index > 3 then
        tab_index = 1
    end
    tabbed_pane.selected_tab_index = tab_index

    local flow = general_table

    flow.add { type = "label", caption = { np("grid-size") } }
    flow.add { type = "textfield", numeric = true, text = tostring(g.grid_size), name = "grid_size" }

    flow.add { type = "label", caption = { np("line-gap") } }
    flow.add { type = "textfield", numeric = true, allow_decimal = true, text = g.line_gap and tostring(g.line_gap) or 0.08, name = "line_gap" }

    flow.add { type = "label", caption = { np("show_hidden") } }
    flow.add { type = "checkbox", state = not not g.show_hidden, name = "show_hidden" }

    flow.add { type = "label", caption = { np("only-researched") } }
    flow.add { type = "checkbox", name = "show_only_researched", state = not not g.show_only_researched }

    flow.add { type = "label", caption = { np("layout-on-selection") } }
    flow.add { type = "checkbox", name = "layout-on-selection", state = not not g.layout_on_selection, tooltip = { np("layout_on_selection_tooltip") } }

    flow.add { type = "label", caption = { np("always_use_full_selection") } }
    flow.add { type = "checkbox", name = "always_use_full_selection", state = not not g.always_use_full_selection, tooltip = { np("always_use_full_selection_tooltip") } }

    flow.add { type = "label", caption = { np("graph_zoom_level") } }
    flow.add { type = "textfield", name = "graph_zoom_level", text = g.graph_zoom_level and tostring(g.graph_zoom_level) or 1, numeric = true, allow_decimal = true }

    flow.add { type = "label", caption = { np("autosave_on_graph_switching") } }
    flow.add { type = "checkbox", name = "autosave_on_graph_switching", state = not not g.autosave_on_graph_switching,
        tooltip = { np("autosave_on_graph_switching_tooltip") } }

    flow.add { type = "label", caption = { np("current_layer") } }
    local current_layer = g.current_layer
    if not current_layer then current_layer = "virtual-signal/signal-yellow" end
    local layer_signal = tools.sprite_to_signal(current_layer)
    local b = flow.add { type = "choose-elem-button", elem_type = "signal", signal = layer_signal,
        name = "current_layer", tooltip = { np("current_layer_tooltip") } }

    flow.add { type = "line" }
    flow.add { type = "line" }
    flow.add { type = "label", caption = { np("visible_layers") } }
    local visible_layers = g.visible_layers
    if not visible_layers then
        visible_layers = {}
    end
    local all_layers = {}
    for _, grecipe in pairs(g.selection) do
        if grecipe.layer then
            all_layers[grecipe.layer] = true
        end
    end
    local layer_flow = flow.add { type = "table", name = "visible_layers", column_count = 6 }
    for layer in pairs(all_layers) do
        local layer_signal = tools.sprite_to_signal(layer)
        b = layer_flow.add { type = "choose-elem-button", elem_type = "signal", signal = layer_signal, tooltip = { np("visible_layers_tooltip") } }
        b.locked = true
        tools.set_name_handler(b, np("visible_layer"))
        if visible_layers[layer] then
            b.style = selected_style
        else
            b.style = unselected_style
        end
    end
    flow.add { type = "line" }
    flow.add { type = "line" }

    flow.add { type = "label", caption = { np("manual_mode") } }
    flow.add { type = "checkbox", state = not not g.manual_mode, name = "manual_mode" }

    flow = production_table

    flow.add { type = "label", caption = { np("use_machine_in_inventory") } }
    flow.add { type = "checkbox", state = not not g.use_machine_in_inventory, name = "use_machine_in_inventory" }

    flow.add { type = "label", caption = { np("filter_machines_by_surface") } }
    flow.add { type = "checkbox", state = not not vars.filter_machines_by_surface, name = "filter_machines_by_surface",
        tooltip = { np("filter_machines_by_surface_tooltip") } }

    flow.add { type = "label", caption = { np("preferred_machines") } }
    local pmachine_flow = flow.add { type = "table", direction = "horizontal", name = "preferred_machines", column_count = 6 }
    set_machine_buttons(g, pmachine_flow)

    flow.add { type = "label", caption = { np("preferred_modules") } }
    local pmodule_flow = flow.add { type = "flow", direction = "horizontal", name = "preferred_modules" }
    set_module_buttons(g, pmodule_flow, g.preferred_modules)

    flow.add { type = "label", caption = { np("preferred_beacon") } }
    b = flow.add { type = "choose-elem-button", elem_type = "entity-with-quality",
        elem_filters = {
            { filter = "type",   type = "beacon" },
            { filter = "hidden", mode = "and",   invert = true } },
        name = "preferred_beacon" }
    b.elem_value = tools.id_to_signal(g.preferred_beacon)

    flow.add { type = "label", caption = { np("preferred_beacon_count") } }
    flow.add { type = "textfield", numeric = true, text = tostring(g.preferred_beacon_count or 0),
        name = "preferred_beacon_count" }

    flow.add { type = "label", caption = { np("preferred_beacon_modules") } }
    local pbeacon_module_flow = flow.add { type = "flow", direction = "horizontal", name = "preferred_beacon_modules" }
    set_module_buttons(g, pbeacon_module_flow, g.preferred_beacon_modules)

    flow.add { type = "label", caption = { np("preferred_fuels") } }
    local pfuel_flow = flow.add { type = "table", direction = "horizontal", name = "preferred_fuels", column_count = 6 }
    set_fuel_buttons(g, pfuel_flow)

    if script.active_mods["quality"] then
        flow.add { type = "label", caption = { np("recipe_quality") } }

        local qualities = {}
        local current_quality = 1
        local index = 1
        for _, q in pairs(prototypes.quality) do
            if not q.hidden then
                table.insert(qualities, { "", "[img=quality." .. q.name .. "] ", q.localised_name })
                if q.name == g.default_recipe_quality then
                    current_quality = index
                end
                index = index + 1
            end
        end
        flow.add { type = "drop-down", items = qualities, selected_index = current_quality, name = "default_recipe_quality" }
    end

    flow.add { type = "label", caption = { np("lab_packs") } }
    local pack_flow = flow.add { type = "table", direction = "horizontal", name = "lab_packs", column_count = 6 }
    set_lab_packs(g, pack_flow)

    mods_flow.add {
        type = "checkbox",
        caption = { np("use_mods_filtering") },
        state = not not vars.use_mods_filtering,
        name = "use_mods_filtering"
    }

    mods_flow.add {
        type = "checkbox",
        caption = { np("auto_select_mod_on_research") },
        tooltip = { np("auto_select_mod_on_research_tooltip") },
        state = not not vars.auto_select_mod_on_research,
        name = "auto_select_mod_on_research"
    }

    local scan_mods_btn = mods_flow.add {
        type = "button",
        caption = { np("scan_known_recipes_mods") },
        tooltip = { np("scan_known_recipes_mods_tooltip") }
    }
    tools.set_name_handler(scan_mods_btn, np("scan_known_recipes_mods"))

    local mods_scroll = mods_flow.add {
        type = "scroll-pane",
        name = "mods_scroll",
        horizontal_scroll_policy = "never",
        vertical_scroll_policy = "auto-and-reserve-space"
    }
    mods_scroll.style.horizontally_stretchable = true
    mods_scroll.style.minimal_height = 200
    mods_scroll.style.maximal_height = 400

    local mods_table = mods_scroll.add { type = "table", column_count = 2, name = "mods_table" }
    local mods_filter = vars.mods_filter or get_known_recipe_mods(player)
    local mod_names = {}
    for mod_name in pairs(script.active_mods) do
        table.insert(mod_names, mod_name)
    end
    table.sort(mod_names, function(a, b) return string.lower(a) < string.lower(b) end)
    for _, mod_name in ipairs(mod_names) do
        mods_table.add {
            type = "checkbox",
            state = not not mods_filter[mod_name],
            tags = { mod_name = mod_name }
        }
        mods_table.add { type = "label", caption = { "?", { "mod-name." .. mod_name }, mod_name } }
    end

    local bpanel = frame.add { type = "flow", direction = "horizontal" }
    local b = bpanel.add { type = "button", caption = { np("save") } }
    tools.set_name_handler(b, np("save"))

    b = bpanel.add { type = "button", caption = { np("cancel") } }
    tools.set_name_handler(b, np("cancel"))

    b = bpanel.add { type = "button", caption = { np("copy") }, tooltip = { np("copy-tooltip") } }
    tools.set_name_handler(b, np("copy"))

    b = bpanel.add { type = "button", caption = { np("paste") }, tooltip = { np("paste-tooltip") } }
    tools.set_name_handler(b, np("paste"))


    frame.force_auto_center()

    create_list_pack(player)
end

---@param e EventData.on_gui_click
---@param add_func fun(LuaGuiElement)
local function blist_on_click(e, add_func)
    if e.button == defines.mouse_button_type.left and e.control then
        local index = e.element.get_index_in_parent()
        local parent = e.element.parent
        if parent then
            add_func(parent)
            for i = #parent.children, index + 1, -1 do
                parent.children[i].elem_value = parent.children[i - 1].elem_value
            end
            e.element.elem_value = nil
        end
    end
end

---@param e EventData.on_gui_elem_changed
---@param add_func fun(LuaGuiElement)
local function blist_on_gui_elem_changed(e, add_func)
    local parent = e.element.parent
    if parent then
        local index = e.element.get_index_in_parent()
        if index == #parent.children then
            if e.element.elem_value then
                add_func(parent)
            end
        elseif not e.element.elem_value then
            e.element.destroy()
        end
    end
end

---@param button_table any
---@return string[]
local function blist_values(button_table)
    local values = {}
    for _, button in pairs(button_table.children) do
        local elem_value = button.elem_value
        if elem_value then
            if type(elem_value) == "string" then
                table.insert(values, elem_value)
            elseif type(elem_value) == "table" then
                local signalid = tools.signal_to_id(elem_value --[[@as SignalFilter]])
                table.insert(values, signalid)
            end
        end
    end
    return values
end

tools.on_named_event(np("preferred_machines"), defines.events.on_gui_click,
    ---@param e EventData.on_gui_click
    function(e)
        blist_on_click(e, add_machine_button)
    end)

tools.on_named_event(np("preferred_machines"), defines.events.on_gui_elem_changed,
    ---@param e EventData.on_gui_elem_changed
    function(e)
        blist_on_gui_elem_changed(e, add_machine_button)
    end)

tools.on_named_event(np("preferred_modules"), defines.events.on_gui_click,
    ---@param e EventData.on_gui_click
    function(e)
        blist_on_click(e, add_module_button)
    end)

tools.on_named_event(np("preferred_modules"), defines.events.on_gui_elem_changed,
    ---@param e EventData.on_gui_elem_changed
    function(e)
        blist_on_gui_elem_changed(e, add_module_button)
    end)

tools.on_named_event(np("preferred_fuels"), defines.events.on_gui_click,
    ---@param e EventData.on_gui_click
    function(e)
        blist_on_click(e, add_fuel_button)
    end)

tools.on_named_event(np("preferred_fuels"), defines.events.on_gui_elem_changed,
    ---@param e EventData.on_gui_elem_changed
    function(e)
        blist_on_gui_elem_changed(e, add_fuel_button)
    end)

tools.on_named_event(np("lab_pack"), defines.events.on_gui_click,
---@param e EventData.on_gui_click
function(e)
    blist_on_click(e, add_pack_button)
end)

tools.on_named_event(np("lab_pack"), defines.events.on_gui_elem_changed,
    ---@param e EventData.on_gui_elem_changed
    function(e)
        blist_on_gui_elem_changed(e, add_pack_button)
    end)

tools.on_named_event(np("close"), defines.events.on_gui_click,
    ---@param e EventData.on_gui_click
    function(e)
        tools.close_panel(game.players[e.player_index], settings_panel_name)
    end
)

---@param player LuaPlayer
---@param frame LuaGuiElement
local function save(player, frame)
    local general_table = tools.get_child(frame, "general_table")
    local production_table = tools.get_child(frame, "production_table")
    local mods_flow = tools.get_child(frame, "mods_flow")
    if not general_table or not production_table or not mods_flow then return end

    local g = gutils.get_graph(player)

    local grid_size_value = tonumber(general_table.grid_size.text)
    if not grid_size_value or grid_size_value < 2 or grid_size_value > 10 then
        player.print({ np("invalid_grid_size") })
        return
    end

    local line_gap_value = tonumber(general_table.line_gap.text)
    if not line_gap_value or line_gap_value < 0.08 or line_gap_value > 1 then
        player.print({ np("invalid_line_gap") })
        return
    end

    local need_selection_change
    local show_hidden_change = general_table.show_hidden.state ~= g.show_hidden

    local always_use_full_selection = general_table.always_use_full_selection.state
    g.autosave_on_graph_switching = general_table.autosave_on_graph_switching.state
    g.layout_on_selection = general_table["layout-on-selection"].state
    g.graph_zoom_level = tonumber(general_table.graph_zoom_level.text)
    g.show_only_researched = general_table.show_only_researched.state
    g.show_hidden = general_table.show_hidden.state
    if grid_size_value ~= g.grid_size or line_gap_value ~= g.line_gap then
        g.grid_size = grid_size_value
        g.line_gap = line_gap_value
        graph.refresh(player, true)
    end

    if g.always_use_fulld_selection ~= always_use_full_selection then
        need_selection_change = true
        g.always_use_full_selection = always_use_full_selection
    end

    local signal = general_table.current_layer.elem_value --[[@as SignalID]]
    g.current_layer = tools.signal_to_sprite(signal)
    local vars = tools.get_vars(player)
    vars.filter_machines_by_surface = production_table.filter_machines_by_surface.state
    vars.use_mods_filtering = mods_flow.use_mods_filtering.state
    vars.auto_select_mod_on_research = mods_flow.auto_select_mod_on_research.state
    local mods_table = tools.get_child(mods_flow, "mods_table")
    if mods_table then
        local mods_filter = {}
        for _, child in pairs(mods_table.children) do
            if child.type == "checkbox" and child.state and child.tags and child.tags.mod_name then
                mods_filter[child.tags.mod_name --[[@as string]]] = true
            end
        end
        vars.mods_filter = mods_filter
    end
    g.use_machine_in_inventory = production_table.use_machine_in_inventory.state
    g.manual_mode = general_table.manual_mode.state
    g.preferred_machines = blist_values(production_table.preferred_machines)
    g.preferred_modules = blist_values(production_table.preferred_modules)
    g.lab_packs = blist_values(production_table.lab_packs)
    g.preferred_beacon = tools.signal_to_id(production_table.preferred_beacon.elem_value --[[@as SignalFilter]])
    g.preferred_beacon_count = tonumber(production_table.preferred_beacon_count.text) or 0
    g.preferred_beacon_modules = blist_values(production_table.preferred_beacon_modules)
    g.preferred_fuels = blist_values(production_table.preferred_fuels)

    local old_default_recipe_quality = g.default_recipe_quality
    local default_quality = production_table.default_recipe_quality
    if default_quality then
        local index = default_quality.selected_index
        if index then
            for _, q in pairs(prototypes.quality) do
                if not q.hidden then
                    index = index - 1
                    if index == 0 then
                        g.default_recipe_quality = q.name
                        break
                    end
                end
            end
        end
    end
    local quality_change = old_default_recipe_quality ~= g.default_recipe_quality

    local visible_layers_flow = general_table.visible_layers
    local visible_layers = {}

    for i = 1, #visible_layers_flow.children do
        local b = visible_layers_flow.children[i]
        local signal = b.elem_value --[[@as SignalID]]
        if signal and b.style.name == selected_style then
            local sprite = tools.signal_to_sprite(signal)
            if sprite then
                visible_layers[sprite] = true
            end
        end
    end
    local layer_change
    if g.visibility == commons.visibility_layers then
        if g.visible_layers then
            if table_size(g.visible_layers) ~= table_size(visible_layers) then
                layer_change = true
            else
                for layer in pairs(visible_layers) do
                    if not g.visible_layers[layer] then
                        layer_change = true
                        break
                    end
                end
            end
        else
            layer_change = true
        end
    end

    g.visible_layers = visible_layers
    if show_hidden_change or layer_change then
        graph.deferred_update(player, { selection_changed = true, do_layout = true })
    elseif quality_change then
        for _, grecipe in pairs(g.selection) do
            if not grecipe.production_config then
                local config = machinedb.get_default_config(g, grecipe.name, {})
                local machine = config and production.compute_machine(g, grecipe, config) or nil
                gutils.sync_recipe_quality_products(g, grecipe, machine)
            end
        end
        graph.deferred_update(player, { selection_changed = true, do_layout = true })
        gutils.fire_production_data_change(g)
    elseif need_selection_change then
        graph.deferred_update(player, {
            do_redraw = true,
            center_on_graph = false,
            selection_changed = true
        })
    else
        gutils.fire_production_data_change(g)
    end
    frame.destroy()
end

tools.on_named_event(np("save"), defines.events.on_gui_click,
    ---@param e EventData.on_gui_click
    function(e)
        local player = game.players[e.player_index]
        local frame = player.gui.screen[settings_panel_name]

        if not frame then return end
        save(player, frame)
    end
)

tools.on_named_event(np("cancel"), defines.events.on_gui_click,
    ---@param e EventData.on_gui_click
    function(e)
        tools.close_panel(game.players[e.player_index], settings_panel_name)
    end
)

tools.on_named_event(np("copy"), defines.events.on_gui_click,
    ---@param e EventData.on_gui_click
    function(e)
        local player = game.players[e.player_index]
        local frame = player.gui.screen[settings_panel_name]
        if not frame then return end

        local production_table = tools.get_child(frame, "production_table")
        if not production_table then return end

        ---@type Graph
        local copy = {}
        copy.preferred_machines = blist_values(production_table.preferred_machines)
        copy.preferred_modules = blist_values(production_table.preferred_modules)
        copy.preferred_beacon = production_table.preferred_beacon.elem_value --[[@as string]]
        copy.preferred_beacon_count = tonumber(production_table.preferred_beacon_count.text) or 0
        copy.preferred_beacon_modules = blist_values(production_table.preferred_beacon_modules)
        copy.preferred_fuels = blist_values(production_table.preferred_fuels)
        local vars = tools.get_vars(player)
        vars.copy_g = copy
    end
)

tools.on_named_event(np("paste"), defines.events.on_gui_click,
    ---@param e EventData.on_gui_click
    function(e)
        local player = game.players[e.player_index]
        local frame = player.gui.screen[settings_panel_name]
        if not frame then return end

        local production_table = tools.get_child(frame, "production_table")
        if not production_table then return end

        ---@type Graph
        local vars = tools.get_vars(player)
        local copy = vars.copy_g
        if not copy then return end

        local g = gutils.get_graph(player)
        if not g then return end

        production_table.preferred_machines.clear()
        set_machine_buttons(copy, production_table.preferred_machines)

        production_table.preferred_modules.clear()
        set_module_buttons(copy, production_table.preferred_modules, copy.preferred_modules)

        production_table.preferred_beacon_modules.clear()
        set_module_buttons(copy, production_table.preferred_beacon_modules, copy.preferred_beacon_modules)

        production_table.preferred_fuels.clear()
        set_fuel_buttons(copy, production_table.preferred_fuels)

        production_table.preferred_beacon.elem_value = copy.preferred_beacon
        production_table.preferred_beacon_count.text = copy.preferred_beacon_count and tostring(copy.preferred_beacon_count) or ""
    end
)


tools.on_event(defines.events.on_gui_confirmed,
    ---@param e EventData.on_gui_confirmed
    function(e)
        if not e.element.valid then return end
        if not tools.is_child_of(e.element, settings_panel_name) then return end

        local player = game.players[e.player_index]
        local frame = player.gui.screen[settings_panel_name]
        save(player, frame)
    end
)

tools.on_named_event(np("visible_layer"), defines.events.on_gui_click,
    ---@param e EventData.on_gui_click
    function(e)
        local player = game.players[e.player_index]
        if not e.element.valid then return end

        local frame = player.gui.screen[settings_panel_name]
        local general_table = tools.get_child(frame, "general_table")
        if not general_table then return end

        if not (e.button ~= defines.mouse_button_type.left or e.control or e.shift or e.alt) then
            local name = e.element.style.name
            if name == selected_style then
                name = unselected_style
            else
                name = selected_style
            end
            e.element.style = name
        elseif not (e.button ~= defines.mouse_button_type.right or e.control or e.shift or e.alt) then
            local signal = e.element.elem_value
            general_table.current_layer.elem_value = signal
        end
    end
)

tools.on_event(defines.events.on_gui_selected_tab_changed,
    ---@param e EventData.on_gui_selected_tab_changed
    function(e)
        if not e.element.valid or e.element.name ~= np("tabbed_pane") then return end

        local player = game.players[e.player_index]
        local vars = tools.get_vars(player)
        vars.settings_tab_index = e.element.selected_tab_index
    end
)

tools.on_named_event(np("scan_known_recipes_mods"), defines.events.on_gui_click,
    ---@param e EventData.on_gui_click
    function(e)
        local player = game.players[e.player_index]
        local frame = player.gui.screen[settings_panel_name]
        if not frame then return end

        local mods_table = tools.get_child(frame, "mods_table")
        if not mods_table then return end

        local active_mods = get_known_recipe_mods(player)

        for _, child in pairs(mods_table.children) do
            if child.type == "checkbox" and child.tags and child.tags.mod_name then
                child.state = not not active_mods[child.tags.mod_name --[[@as string]]]
            end
        end
    end
)

tools.on_event(defines.events.on_research_finished,
    ---@param e EventData.on_research_finished
    function(e)
        local tech = e.research
        if not tech or not tech.valid then return end

        local has_recipe = false
        local effects = tech.prototype.effects
        if effects then
            for _, effect in pairs(effects) do
                if effect.type == "unlock-recipe" then
                    has_recipe = true
                    break
                end
            end
        end
        if not has_recipe then return end

        local ok, history = pcall(prototypes.get_history, "technology", tech.name)
        local mod_name = ok and history and history.created
        if not mod_name then return end

        for _, player in pairs(tech.force.players) do
            local vars = tools.get_vars(player)
            if vars.auto_select_mod_on_research then
                if not vars.mods_filter then
                    vars.mods_filter = {}
                end
                vars.mods_filter[mod_name] = true

                local frame = player.gui.screen[settings_panel_name]
                if frame then
                    local mods_table = tools.get_child(frame, "mods_table")
                    if mods_table then
                        for _, child in pairs(mods_table.children) do
                            if child.type == "checkbox" and child.tags and child.tags.mod_name == mod_name then
                                child.state = true
                                break
                            end
                        end
                    end
                end
            end
        end
    end
)


---@param player LuaPlayer
function settings_panel.close(player)
    tools.close_panel(player, settings_panel_name)
end

return settings_panel
