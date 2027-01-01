local commons = require("scripts.commons")
local tools = require("scripts.tools")
local translations = require("scripts.translations")
local graph = require("scripts.graph")
local gutils = require("scripts.gutils")
local machinedb = require("scripts.machinedb")
local production = require("scripts.production")

local prefix = commons.prefix

local function np(name)
    return prefix .. "-saving." .. name
end

local panel_name = np("frame")
local export_panel_name = np("export_frame")
local import_panel_name = np("import_frame")

tools.add_panel_name(panel_name)
tools.add_panel_name(export_panel_name)
tools.add_panel_name(import_panel_name)

local saving = {}
local button_size = 28

---@param player LuaPlayer
local function close_transfer_frames(player)
    tools.close_panel(player, export_panel_name)
    tools.close_panel(player, import_panel_name)
end

---@param flow LuaGuiElement
---@param save Saving
---@param signal SignalID?
---@return boolean
local function is_valid_signal(signal)
    if not signal or not signal.name then return false end
    if signal.quality and not prototypes.quality[signal.quality] then
        signal.quality = nil
    end
    local stype = signal.type or "item"
    if stype == "item" then
        return prototypes.item[signal.name] ~= nil
    elseif stype == "fluid" then
        return prototypes.fluid[signal.name] ~= nil
    elseif stype == "virtual" or stype == "virtual-signal" then
        return prototypes.virtual_signal[signal.name] ~= nil
    end
    return false
end

---@param sprite string?
---@return SignalID
local function safe_signal_from_sprite(sprite)
    if sprite then
        local signal = tools.sprite_to_signal(sprite)
        if is_valid_signal(signal) then
            ---@cast signal -nil
            return signal
        end
    end
    return { type = "virtual", name = "signal-I" }
end

---@param flow LuaGuiElement
---@param save Saving
local function load_current_header(flow, save)
    flow.icon1.elem_value = safe_signal_from_sprite(save.icon1)
    flow.icon2.elem_value = safe_signal_from_sprite(save.icon2)
    flow.label.text = save.label
end

---@param player LuaPlayer
function saving.clear_current(player)
    local vars = tools.get_vars(player)
    vars.saving_current = nil
    local frame = player.gui.screen[panel_name]
    if not (frame and frame.valid) then return end
    local flow = tools.get_child(frame, "new_flow")
    if not flow then return end
    flow.icon1.elem_value = nil
    flow.icon2.elem_value = nil
    flow.label.text = ""
end

---@param player_index integer
function saving.create(player_index)
    local player = game.players[player_index]
    local vars = tools.get_vars(player)
    local g = gutils.get_graph(player)

    if not g then return end

    if (player.gui.screen[panel_name]) then
        saving.close(player)
    end

    ---@type Params.create_standard_panel
    local params                           = {
        panel_name           = panel_name,
        title                = { np("title") },
        is_draggable         = true,
        close_button_name    = np("close"),
        close_button_tooltip = np("close_button_tooltip"),
        create_inner_frame   = true
    }
    local height                           = player.mod_settings["factory_graph-saving-height"].value --[[@as int]]

    local frame, inner_frame               = tools.create_standard_panel(player, params)
    frame.style.minimal_width              = 400
    frame.style.minimal_height             = 400
    frame.style.maximal_height             = height

    local newflow                          = inner_frame.add { type = "flow", name = "new_flow" }
    newflow.style.horizontally_stretchable = true
    newflow.style.bottom_margin            = 7
    local bnew1                            = newflow.add { type = "choose-elem-button", elem_type = "signal", name = "icon1" }
    bnew1.style.size                       = button_size
    tools.set_name_handler(bnew1, np("icon1"))
    local bnew2                              = newflow.add { type = "choose-elem-button", elem_type = "signal", name = "icon2" }
    bnew2.style.size                         = button_size
    local newlabel                           = newflow.add { type = "textfield", name = "label" }
    newlabel.style.horizontally_stretchable  = true
    local bsave                              = newflow.add { type = "sprite-button", sprite = prefix .. "_save_white", hovered_sprite = "utility/confirm_slot", name = np("save"), tooltip = { np("save-tooltip") } }
    bsave.style.size                         = button_size
    bsave.style.padding                      = 4
    local bexport                            = newflow.add { type = "sprite-button", sprite = prefix .. "_export_white", hovered_sprite = "utility/export", name = np("export"), tooltip = { np("export-tooltip") } }
    bexport.style.size                       = button_size
    bexport.style.padding                    = 4
    local bimport                            = newflow.add { type = "sprite-button", sprite = prefix .. "_import_white", hovered_sprite = "utility/import", name = np("import"), tooltip = { np("import-tooltip") } }
    bimport.style.size                       = button_size
    bimport.style.padding                    = 4

    local scroll                             = inner_frame.add { type = "scroll-pane",
        horizontal_scroll_policy = "never", vertical_scroll_policy = "auto-and-reserve-space" }
    scroll.style.horizontally_stretchable    = true

    local container                          = scroll.add { type = "table", column_count = 1, name = "save_list" }
    container.style.horizontally_stretchable = true

    if vars.saving_current then
        load_current_header(newflow, vars.saving_current)
    end

    ---@type Saving[]
    local saves = vars.saves
    if not saves then
        saves = {}
    end

    saving.update(player, container)
    local location = vars.saving_location
    if location then
        frame.location = location
    else
        frame.force_auto_center()
    end
end

---@param player LuaPlayer
---@param container LuaGuiElement
function saving.update(player, container)
    local vars  = tools.get_vars(player)

    ---@type Saving[]
    local saves = vars.saves
    if not saves then
        saves = {}
    end
    container.clear()
    for _, save in pairs(saves) do
        local line = container.add { type = "flow", direction = "horizontal" }

        local cb = line.add { type = "checkbox", tooltip = { np("pinned-tooltip") }, name = "pinned", state = not not save.pinned }
        cb.style.margin = 5
        cb.style.horizontal_align = "center"
        tools.set_name_handler(cb, np("pin"))

        local signal1 = safe_signal_from_sprite(save.icon1)
        local b       = line.add { type = "choose-elem-button", elem_type = "signal", signal = signal1, tooltip = { np("load-tooltip") }, name = "b1" }
        b.locked      = true
        b.style.size  = button_size
        tools.set_name_handler(b, np("load"))

        local signal2 = safe_signal_from_sprite(save.icon2)
        b             = line.add { type = "choose-elem-button", elem_type = "signal", signal = signal2, tooltip = { np("load-tooltip") }, name = "b2" }
        b.locked      = true
        b.style.size  = button_size
        tools.set_name_handler(b, np("load"))

        local flow_text                          = line.add { type = "flow", direction = "vertical" }
        flow_text.style.horizontally_stretchable = true

        local ftext                              = flow_text.add { type = "label", caption = save.label }
        ftext.style.horizontally_stretchable     = true

        local bdelete                            = line.add { type = "sprite-button", sprite = prefix .. "_delete", tooltip = { np("delete-tooltip") } }
        bdelete.style.size                       = 32
        tools.set_name_handler(bdelete, np("delete"))
    end

    saving.update_selection(container)
end

---@param container LuaGuiElement
function saving.update_selection(container)
    local player = game.players[container.player_index]
    local frame = player.gui.screen[panel_name]

    if not (frame and frame.valid) then return end
    local flow = tools.get_child(frame, "new_flow")
    if not flow then return end

    local vars  = tools.get_vars(player)
    local saves = vars.saves
    if not saves then return end

    local s1 = flow.icon1.elem_value --[[@as SignalID]]
    local ls1 = tools.signal_to_sprite(s1)
    local s2 = flow.icon2.elem_value --[[@as SignalID]]
    local ls2 = tools.signal_to_sprite(s2)
    local s3 = flow.label.text

    local default_style = prefix .. "_small_slot_button_default"
    local hstyle = prefix .. "_small_slot_button_yellow"
    for i = 1, math.min(#container.children, #saves) do
        local save = saves[i]
        local line = container.children[i]

        local style = default_style
        if (save.icon1 == ls1 and save.icon2 == ls2 and save.label == s3) then
            style = hstyle
        end
        line.b1.style = style
        line.b2.style = style
    end
end

---@param player LuaPlayer
function saving.close(player)
    local frame = player.gui.screen[panel_name]
    if frame and frame.valid then
        tools.get_vars(player).saving_location = frame.location
        frame.destroy()
    end
end

---@param icon string?
---@return string
local function get_proto(icon)
    if not icon then
        return ""
    end
    local s_icon = tools.sprite_to_signal(icon)
    if not s_icon then return "" end
    if s_icon.type == "item" then
        ---@type LuaItemPrototype
        local proto = prototypes.item[s_icon.name]
        return "A " .. proto.group.order .. " " .. proto.subgroup.order .. " " .. proto.order
    elseif s_icon.type == "fluid" then
        ---@type LuaFluidPrototype
        local proto = prototypes.fluid[s_icon.name]
        return "B " .. proto.group.order .. " " .. proto.subgroup.order .. " " .. proto.order
    elseif s_icon.type == "virtual" then
        ---@type LuaVirtualSignalPrototype
        local proto = prototypes.virtual_signal[s_icon.name]
        return "C " .. proto.subgroup.order .. " " .. proto.order
    else
        return ""
    end
end

---@param icon1 string?
---@param icon2 string?
---@return string
---@return string
local function compare_icon(icon1, icon2)
    local c1 = get_proto(icon1)
    local c2 = get_proto(icon2)
    return c1, c2
end

---@param player LuaPlayer
function saving.sort(player)
    local vars = tools.get_vars(player)

    ---@type Saving[]
    local saves = vars.saves
    if not saves then
        return
    end

    table.sort(saves,
        ---@param s1 Saving
        ---@param s2 Saving
        function(s1, s2)
            if s1.pinned then
                if not s2.pinned then
                    return true
                end
            elseif s2.pinned then
                return false
            end

            local c1, c2 = compare_icon(s1.icon1, s2.icon1)
            if c1 ~= c2 then return c1 < c2 end
            c1, c2 = compare_icon(s1.icon2, s2.icon2)
            if c1 ~= c2 then return c1 < c2 end
            return s1.label < s2.label
        end)
end

---@param g Graph
---@param save Saving
local function update_save(g, save)
    local data = gutils.create_saving_data(g)
    local json = helpers.table_to_json(data)
    json       = helpers.encode_string(json) --[[@as string]]
    save.json  = json
end

tools.on_named_event(np("save"), defines.events.on_gui_click,
    ---@param e EventData.on_gui_click
    function(e)
        local player = game.players[e.player_index]
        local vars = tools.get_vars(player)
        local g = gutils.get_graph(player)

        local frame = player.gui.screen[panel_name]
        if not (frame and frame.valid) then return end

        local new_flow = tools.get_child(frame, "new_flow")
        if not new_flow then return end

        if not (e.control or e.alt) then
            ---@type Saving
            local save = {}
            save.icon1 = tools.signal_to_sprite(new_flow.icon1.elem_value --[[@as SignalID]])
            save.icon2 = tools.signal_to_sprite(new_flow.icon2.elem_value --[[@as SignalID]])
            save.label = tools.trim(new_flow.label.text)

            if not save.icon1 or e.shift then
                local first, second
                save.icon1 = nil
                save.icon2 = nil
                save.label = nil
                for name, value in pairs(g.iovalues) do
                    if type(value) == "number" then
                        if not first then
                            first = name
                        else
                            second = name
                            break
                        end
                    end
                end
                if not first then
                    local machines = production.get_machines(g)
                    if machines and #machines > 0 then
                        local last = machines[#machines]
                        local products = last.grecipe.products
                        if #products > 0 then
                            first = products[1].name
                            if #products > 1 then
                                second = products[1].name
                            end
                        end
                    end
                end

                if not second then second = first end
                if first then
                    local sfirst = tools.id_to_signal(first)
                    new_flow.icon1.elem_value = sfirst
                    save.icon1 = tools.signal_to_sprite(sfirst)
                    save.label = gutils.get_product_name(player, first)
                    new_flow.label.text = save.label
                end
                if second then
                    local ssecond = tools.id_to_signal(second)
                    new_flow.icon2.elem_value = ssecond
                    save.icon2 = tools.signal_to_sprite(ssecond)
                end
            end

            if not save.icon1 then
                player.print { np("missing_icon") }
                return
            end
            if save.label == "" then
                player.print { np("missing_label") }
                return
            end

            update_save(g, save)

            ---@type Saving[]
            local saves = vars.saves
            if not saves then
                saves = {}
                vars.saves = saves
            end
            if not e.shift then
                for _, existing in pairs(saves) do
                    if existing.icon1 == save.icon1 and
                        existing.icon2 == save.icon2 and
                        existing.label == save.label then
                        existing.json = save.json
                        save = existing
                        goto done
                    end
                end
            else
                local existing_saves = {}
                for _, existing in pairs(saves) do
                    local key = existing.icon1 .. ":" .. existing.icon2
                    existing_saves[key] = true
                end
                local current_key = save.icon1 .. ":" .. save.icon2
                if existing_saves[current_key] then
                    local found_icon2
                    for i = 1, 9 do
                        local icon2 = "virtual-signal/signal-" .. i
                        local test_key = save.icon1 .. ":" .. icon2
                        if not existing_saves[test_key] then
                            found_icon2 = icon2
                            break
                        end
                    end
                    if found_icon2 then
                        save.icon2 = found_icon2
                    else
                        player.print({np("existing")})
                        local container = tools.get_child(frame, "save_list")
                        saving.update(player, container)
                        return
                    end
                end
            end
            table.insert(saves, save)
            ::done::
            save.pinned = true
            saving.sort(player)

            vars.saving_current = save
            load_current_header(new_flow, save)

            local container = tools.get_child(frame, "save_list")
            if not container then return end
            saving.update(player, container)

            if not game.is_multiplayer() and player.mod_settings["factory_graph-saving-auto"].value then
                game.auto_save("factory-graph")
            end
        end
        --saving.close(player)
    end)

tools.on_named_event(np("close"), defines.events.on_gui_click,
    function(e)
        saving.close(game.players[e.player_index])
    end)

tools.on_named_event(np("export"), defines.events.on_gui_click,
    ---@param e EventData.on_gui_click
    function(e)
        local player = game.players[e.player_index]
        local g = gutils.get_graph(player)
        if not g then return end

        local data = gutils.create_saving_data(g)
        local json = helpers.table_to_json(data)
        local encoded = helpers.encode_string(json) --[[@as string]]

        close_transfer_frames(player)

        ---@type Params.create_standard_panel
        local params = {
            panel_name           = export_panel_name,
            title                = { np("export_title") },
            is_draggable         = true,
            close_button_name    = np("export_close"),
            close_button_tooltip = { np("close_button_tooltip") },
            create_inner_frame   = true
        }
        local frame, inner_frame = tools.create_standard_panel(player, params)

        local textbox = inner_frame.add {
            type = "text-box",
            name = "export_text",
            text = encoded
        }
        textbox.read_only = true
        textbox.word_wrap = true
        textbox.style.width = 500
        textbox.style.height = 300
        textbox.select_all()
        textbox.focus()

        local btn_flow = inner_frame.add { type = "flow", direction = "horizontal" }
        btn_flow.style.top_margin = 6
        btn_flow.style.horizontally_stretchable = true
        local spacer = btn_flow.add { type = "empty-widget" }
        spacer.style.horizontally_stretchable = true
        btn_flow.add { type = "button", caption = { np("close") }, name = np("export_close") }

        frame.force_auto_center()
    end)

tools.on_named_event(np("export_close"), defines.events.on_gui_click,
    ---@param e EventData.on_gui_click
    function(e)
        tools.close_panel(game.players[e.player_index], export_panel_name)
    end)

tools.on_named_event(np("import"), defines.events.on_gui_click,
    ---@param e EventData.on_gui_click
    function(e)
        local player = game.players[e.player_index]
        local g = gutils.get_graph(player)
        if not g then return end

        close_transfer_frames(player)

        ---@type Params.create_standard_panel
        local params = {
            panel_name           = import_panel_name,
            title                = { np("import_title") },
            is_draggable         = true,
            close_button_name    = np("import_close"),
            close_button_tooltip = { np("close_button_tooltip") },
            create_inner_frame   = true
        }
        local frame, inner_frame = tools.create_standard_panel(player, params)

        local textbox = inner_frame.add {
            type = "text-box",
            name = "import_text"
        }
        textbox.word_wrap = true
        textbox.style.width = 500
        textbox.style.height = 300
        textbox.focus()

        local btn_flow = inner_frame.add { type = "flow", direction = "horizontal" }
        btn_flow.style.top_margin = 6
        btn_flow.style.horizontally_stretchable = true
        local spacer = btn_flow.add { type = "empty-widget" }
        spacer.style.horizontally_stretchable = true
        btn_flow.add { type = "button", caption = { np("close") }, name = np("import_close") }
        btn_flow.add { type = "button", caption = { np("import_confirm") }, name = np("import_confirm"), style = "confirm_button" }

        frame.force_auto_center()
    end)

tools.on_named_event(np("import_close"), defines.events.on_gui_click,
    ---@param e EventData.on_gui_click
    function(e)
        tools.close_panel(game.players[e.player_index], import_panel_name)
    end)

---@param player LuaPlayer
---@param data SavingData
---@return string? icon1
---@return string? icon2
---@return string label
local function derive_import_header(player, data)
    local first, second
    if data.config and data.config.iovalues then
        for name, value in pairs(data.config.iovalues) do
            if type(value) == "number" and is_valid_signal(tools.id_to_signal(name)) then
                if not first then
                    first = name
                else
                    second = name
                    break
                end
            end
        end
    end
    if not first and data.selection then
        for _, rec in pairs(data.selection) do
            local proto = gutils.get_recipe_prototype(rec.name)
                or gutils.get_recipe_prototype(gutils.get_recipe_base_name(rec.name))
            if proto and proto.products and #proto.products > 0 then
                for _, p in pairs(proto.products) do
                    local pid = p.type .. "/" .. p.name
                    if is_valid_signal(tools.id_to_signal(pid)) then
                        if not first then
                            first = pid
                        elseif not second then
                            second = pid
                            break
                        end
                    end
                end
                if first then break end
            end
        end
    end

    if not second then second = first end

    local icon1, icon2, label
    if first then
        local sfirst = tools.id_to_signal(first)
        if is_valid_signal(sfirst) then
            icon1 = tools.signal_to_sprite(sfirst)
        end
        label = gutils.get_product_name(player, first) or first
    end
    if second then
        local ssecond = tools.id_to_signal(second)
        if is_valid_signal(ssecond) then
            icon2 = tools.signal_to_sprite(ssecond)
        end
    end

    if not icon1 then
        icon1 = "virtual-signal/signal-I"
        icon2 = "virtual-signal/signal-I"
    end
    if not icon2 then icon2 = icon1 end
    if not label or label == "" then label = "Imported" end

    return icon1, icon2, label
end

tools.on_named_event(np("import_confirm"), defines.events.on_gui_click,
    ---@param e EventData.on_gui_click
    function(e)
        local player = game.players[e.player_index]
        local vars = tools.get_vars(player)
        local g = gutils.get_graph(player)
        if not g then return end

        local import_frame = player.gui.screen[import_panel_name]
        if not (import_frame and import_frame.valid) then return end

        local textbox = tools.get_child(import_frame, "import_text")
        if not textbox then return end

        local text = tools.trim(textbox.text)
        if text == "" then
            player.print { np("import_invalid") }
            return
        end

        local json = helpers.decode_string(text)
        if not json then
            player.print { np("import_invalid") }
            return
        end

        local data = helpers.json_to_table(json) --[[@as SavingData]]
        if type(data) ~= "table" or type(data.config) ~= "table" or type(data.selection) ~= "table" then
            player.print { np("import_invalid") }
            return
        end

        local icon1, icon2, base_label = derive_import_header(player, data)

        ---@type Saving[]
        local saves = vars.saves
        if not saves then
            saves = {}
            vars.saves = saves
        end

        local label = base_label
        local suffix = 2
        while true do
            local exists = false
            for _, existing in pairs(saves) do
                if existing.icon1 == icon1 and existing.icon2 == icon2 and existing.label == label then
                    exists = true
                    break
                end
            end
            if not exists then break end
            label = base_label .. " (" .. suffix .. ")"
            suffix = suffix + 1
        end

        ---@type Saving
        local save = {
            icon1 = icon1,
            icon2 = icon2,
            label = label,
            json = text,
            pinned = true
        }
        table.insert(saves, save)
        saving.sort(player)
        vars.saving_current = save

        graph.load_saving(g, data)
        gutils.reset_scanned_recipes(player, true)

        local frame = player.gui.screen[panel_name]
        if frame and frame.valid then
            local new_flow = tools.get_child(frame, "new_flow")
            if new_flow then
                load_current_header(new_flow, save)
            end
            local container = tools.get_child(frame, "save_list")
            if container then
                saving.update(player, container)
            end
        end

        close_transfer_frames(player)
    end)

tools.on_named_event(np("delete"), defines.events.on_gui_click,
    ---@param e EventData.on_gui_click
    function(e)
        local player = game.players[e.player_index]
        local vars = tools.get_vars(player)
        local g = gutils.get_graph(player)

        local line = e.element.parent
        if not line then return end
        local index = line.get_index_in_parent()
        local saves = vars.saves

        if saves[index] == vars.saving_current then
            vars.saving_current = nil
            saving.clear_current(player)
        end
        table.remove(saves, index)
        local frame = player.gui.screen[panel_name]
        if not (frame and frame.valid) then return end
        local container = tools.get_child(frame, "save_list")
        if not container then return end
        local parent = line.parent --[[@as LuaGuiElement]]
        saving.update(player, container)
        saving.update_selection(parent)
    end)

tools.on_named_event(np("load"), defines.events.on_gui_click,
    ---@param e EventData.on_gui_click
    function(e)
        local player = game.players[e.player_index]
        local vars = tools.get_vars(player)
        local g = gutils.get_graph(player)
        local frame = player.gui.screen[panel_name]
        if not (frame and frame.valid) then return end
        if e.alt then return end

        local line = e.element.parent
        if not line then return end

        ---@type Saving[]
        local saves = vars.saves
        local index = line.get_index_in_parent()
        local save = saves[index]

        if not (e.button ~= defines.mouse_button_type.left or e.shift) then
            local json = helpers.decode_string(save.json) --[[@as string]]
            local data = helpers.json_to_table(json) --[[@as SavingData]]
            local new_flow = tools.get_child(frame, "new_flow")
            if new_flow then
                load_current_header(new_flow, save)
            end
            ---@type Saving
            local saving_current = vars.saving_current
            if (e.control or g.autosave_on_graph_switching) and saving_current then
                if saving_current.icon1 ~= save.icon1 or
                    saving_current.icon2 ~= save.icon2 or
                    saving_current.label ~= save.label then
                    update_save(g, saving_current)
                end
            end
            vars.saving_current = save
            graph.load_saving(g, data)
            saving.update_selection(line.parent)
        elseif not (e.button ~= defines.mouse_button_type.left or not e.shift or e.control) then
            local json = helpers.decode_string(save.json) --[[@as string]]
            local data = helpers.json_to_table(json) --[[@as SavingData]]
            graph.import_saving(g, data)
        end
        gutils.reset_scanned_recipes(player, true)
    end)

tools.on_named_event(np("icon1"), defines.events.on_gui_elem_changed,
    ---@param e EventData.on_gui_elem_changed
    function(e)
        local player = game.players[e.player_index]
        if not (e.element and e.element.valid) then return end

        local signal = e.element.elem_value --[[@as SignalID]]
        local parent = e.element.parent
        if not parent then return end

        parent.icon2.elem_value = signal
        if signal and parent.label and parent.label.text == "" then
            if not signal.type or signal.type == "item" then
                parent.label.text = translations.get_item_name(e.player_index, signal.name) or ""
            elseif signal.type == "fluid" then
                parent.label.text = translations.get_fluid_name(e.player_index, signal.name) or ""
            end
        end
    end)


tools.on_named_event(np("pin"), defines.events.on_gui_checked_state_changed,
    ---@param e EventData.on_gui_checked_state_changed
    function(e)
        local player = game.players[e.player_index]
        local vars = tools.get_vars(player)
        local g = gutils.get_graph(player)
        local frame = player.gui.screen[panel_name]
        if not (frame and frame.valid) then return end

        local line = e.element.parent
        if not line then return end

        ---@type Saving[]
        local saves = vars.saves
        local index = line.get_index_in_parent()
        local save = saves[index]

        save.pinned = e.element.state or nil
        saving.sort(player)

        local container = tools.get_child(frame, "save_list")
        if not container then return end
        saving.update(player, container)
    end)

tools.on_configuration_changed(
---@param data ConfigurationChangedData
    function(data)
        for _, player in pairs(game.players) do
            local vars  = tools.get_vars(player)
            ---@type Saving[]
            local saves = vars.saves
            if not saves then goto next_player end

            local new_saves = {}
            for _, save in pairs(saves) do
                if not tools.check_sprite(save.icon1) then goto next_save end
                if not tools.check_sprite(save.icon2) then goto next_save end

                table.insert(new_saves, save)
                ::next_save::
            end
            vars.saves = new_saves
            ::next_player::
        end
    end)

return saving
