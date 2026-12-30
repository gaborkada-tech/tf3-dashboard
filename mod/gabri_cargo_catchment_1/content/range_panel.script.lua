local translate = _
local react = ug_require "::/gui/main/react.lua"
local builtin = ug_require "::/gui/main/builtin.lua"
local engineReact = ug_require "::/gui/main/engine_react_util.tl"
local modArea = ug_require "::/gui/main/main_mod_button_area.tl"
local range = ug_require "gabri_cargo_catchment_1::/live_range.lua"

local function send(value, event)
    -- Timer callbacks run in parallel with a restricted API. Commands must be
    -- created and sent on the main thread, after that work has joined.
    react.enqueueJoin(function()
        api.cmd.sendCommand(api.cmd.makeScriptingSendEventCmd(range.script, range.id, event or range.event, value))
    end, "Cargo range update")
end

-- Saved placement defaults are copied into each new station's parameters.
local function buildControls(nativeParam)
    local scope = nativeParam and nativeParam.scriptParam and range.scopeForParam(nativeParam.scriptParam) or "cargo"
    local passenger = scope == "passenger"
    local maintenance = scope == "maintenance"
    local label = translate(nativeParam and nativeParam.scriptParam and nativeParam.scriptParam.name or range.label)
    local ownsShortcuts = not maintenance or (nativeParam and nativeParam.scriptParam.name ~= range.hangarLabel and nativeParam.scriptParam.name ~= translate(range.hangarLabel))
    local default = range.defaultFor(scope)
    local event = maintenance and range.maintenanceEvent or passenger and range.passengerEvent or range.event
    local extraClass = maintenance and (ownsShortcuts and ", marangg-maintenance-range" or ", marangg-maintenance-range-no-shortcuts") or passenger and ", marangg-passenger-range" or ""
    local alive = react.useRef(true)
    local native = react.useRef(nativeParam)
    native:set(nativeParam)
    local preview = react.useRef({ value = nil, queued = false })
    local syncPreview = function(value)
        local param = native:get()
        if not alive:get() or not param then return end
        local latest = preview:get()
        latest.value = value
        if latest.queued or param.currentValue == value then return end
        latest.queued = true
        react.enqueueJoin(function()
            local active = native:get()
            local update = preview:get()
            update.queued = false
            if alive:get() and active and active.currentValue ~= update.value then active.onValueChange(update.value) end
        end, "Cargo range construction parameter")
    end
    local selected = react.useState(math.floor(range.getMultiplier(scope) * 4))
    local confirmation = react.useState(false)
    local pending = react.useRef({ ticks = -1, value = selected:old() / 4, awaiting = false })
    local status = engineReact.useStepStateTimer(function()
        local s = range.readState()
        return string.format("%.2fx|%d|%d|%d|%d|%s|%d|%s", range.getMultiplier(scope),
            s.completed or 0, s.total or 0, #(s.failed or {}), (s.skipped or 0) + (s.unconfirmed or 0),
            tostring(s.busy == true), #(s.undoEntries or {}), tostring(s.batchMode))
    end, 0.25)

    local select = function(value)
        confirmation:set(false)
        selected:set(value)
        pending:set({ ticks = 1, value = value / 4, awaiting = false })
        -- Preview changes on the next main-thread join. Debounce saving the
        -- placement default; existing stations are not affected by this event.
        syncPreview(value / 4)
    end
    local flush = function()
        local p = pending:get()
        if p and p.ticks >= 0 then
            p.ticks = -1
            p.awaiting = true
            syncPreview(p.value)
            send(p.value, event)
        end
    end
    react.onUnmount(function()
        flush()
        alive:set(false)
        native:set(nil)
    end)
    if nativeParam and ownsShortcuts then
        local function directShortcut(direction)
            react.enqueueJoin(function()
                if not alive:get() or range.shortcutsBlocked then return end
                local value = math.floor(pending:get().value * 4 + 0.5)
                local nextValue = math.max(1, math.min(range.steps, value + direction))
                if nextValue ~= value then select(nextValue) end
            end, "Cargo range direct shortcut")
        end
        -- Register on the visible control as well as the construction action.
        -- Native input routing selects one handler; neither bypasses key remaps.
        react.useInputAction("constructOpt5", react.iaHandler(function() directShortcut(-1) end,
            function() return alive:get() and not range.shortcutsBlocked end, label, true))
        react.useInputAction("constructOpt6", react.iaHandler(function() directShortcut(1) end,
            function() return alive:get() and not range.shortcutsBlocked end, label, true))
        react.onEvent(range.shortcutEvent, function(_, direction)
            if not alive:get() or (direction ~= 1 and direction ~= -1) then return end
            local value = math.floor(pending:get().value * 4 + 0.5)
            local nextValue = math.max(1, math.min(range.steps, value + direction))
            if nextValue ~= value then select(nextValue) end
        end)
    end
    react.onStepTimer(function()
        local p = pending:get()
        if not p then return end
        if p.ticks > 0 then
            p.ticks = p.ticks - 1
        elseif p.ticks == 0 then
            flush()
        else
            -- Synchronise the controls after the simulation acknowledges
            -- a command, without snapping back while the command is pending.
            local actual = range.getMultiplier(scope)
            if not p.awaiting or actual == p.value then
                p.awaiting = false
                p.value = actual
                local value = math.floor(actual * 4)
                if selected:old() ~= value then selected:set(value) end
                syncPreview(actual)
            end
        end
    end, 0.1, false)

    local s = range.readState()
    -- Reading the status state registers the render dependency.
    status:old()
    local statusText
    if s.busy then
        if (s.completed or 0) < (s.total or 0) then
            statusText = string.format("%s: %d / %d", s.batchMode == "undo" and translate("Undoing") or translate("Updating"), s.completed or 0, s.total or 0)
        else statusText = translate("Checking station updates...") end
    elseif #(s.failed or {}) > 0 then
        local ids = {}
        for index, entity in ipairs(s.failed) do
            if index > 3 then break end
            ids[#ids + 1] = "#" .. tostring(entity)
        end
        statusText = translate(s.batchScope == "maintenance" and "Could not update depot " or "Could not update station ") .. table.concat(ids, ", ")
            .. (#s.failed > 3 and string.format(translate(" (+%d more)"), #s.failed - 3) or "")
    elseif (s.unconfirmed or 0) > 0 then
        local ids = {}
        for index, entity in ipairs(s.unconfirmedStations or {}) do
            if index > 3 then break end
            ids[#ids + 1] = "#" .. tostring(entity)
        end
        statusText = translate(s.batchScope == "maintenance" and "Update unconfirmed for depot " or "Update unconfirmed for station ") .. table.concat(ids, ", ")
            .. ((s.unconfirmed or 0) > 3 and string.format(translate(" (+%d more)"), s.unconfirmed - 3) or "")
    end

    local classes = "marangg-cargo-range-panel, marangg-cargo-range-compact" .. extraClass
    local sliderClasses = "marangg-cargo-range-slider, marangg-cargo-range-compact" .. extraClass
    local children = {
        builtin.TextView{ text = string.format("%s: %.2fx", label, selected:old() / 4) },
        builtin.Slider{
            meta = {
                class = sliderClasses,
                -- Keep mouse dragging from taking keyboard focus away from
                -- construction. Gamepad users still need a focusable slider.
                disableFocusableRecursive = api.util.getInputMode() ~= api.type["enum"].InputMode.Gamepad,
            },
            disableGamepadNavigation = nativeParam and nativeParam.disableGamepadNavigation,
            min = 1, max = range.steps, step = 1, pageStep = 4,
            horizontal = true, drawGroove = true, withTicks = true,
            value = selected:old(), onValueChange = select,
        },
        builtin.FlowLayout{
            meta = { class = "marangg-cargo-range-actions" },
            children = {
                builtin.Button{ meta = { class = "marangg-cargo-range-action" .. extraClass }, content = builtin.TextView{ text = (passenger or maintenance) and translate("Reset to 1x") or translate("Reset to 2x") }, onClick = function() select(default * 4) end },
                builtin.Button{ meta = { class = "marangg-cargo-range-action" .. extraClass, enabled = not s.busy, tooltip = range.formatTooltip(maintenance and translate("Update supported depots, maintenance buildings and airport/heliport hangars. Passenger and cargo coverage are unchanged.") or passenger and translate("Update supported passenger stations and shared harbour, airport and helicopter facilities. Shared cargo coverage also changes; cargo-only stations and mixed trains are unchanged.") or translate("Update supported cargo stations and the Include mixed stations choice.")) }, content = builtin.TextView{ text = maintenance and translate("Apply to all depots") or translate("Apply to all stations") }, onClick = function()
                    if s.busy then return end
                    local value, mixed = selected:old() / 4, not passenger and not maintenance and range.getSelectedMixed()
                    confirmation:set({value=value, mixed=mixed, count=range.countTargets(value, mixed, scope)})
                end },
            },
        },
    }
    if confirmation:old() then
        local choice = confirmation:old()
        local buttons = builtin.FlowLayout{
            meta = { class = "marangg-cargo-range-actions" },
            children = {
                builtin.Button{ meta = { class = "secondary, marangg-cargo-range-confirm-button" }, content = builtin.TextView{ text = translate("Cancel") }, onClick = function()
                    confirmation:set(false)
                end },
                builtin.Button{ meta = { class = "primary, marangg-cargo-range-confirm-button", enabled = choice.count > 0 }, content = builtin.TextView{ text = translate("Apply to all") }, onClick = function()
                    local confirmed = confirmation:old()
                    if not alive:get() or not confirmed or confirmed.count == 0 then return end
                    confirmation:set(false)
                    pending:set({ ticks = -1, value = confirmed.value, awaiting = true })
                    syncPreview(confirmed.value)
                    send({multiplier=confirmed.value, includeMixed=confirmed.mixed, scope=scope}, range.applyEvent)
                end },
            },
        }
        -- Replace the action links while confirming, keeping a single clear
        -- choice inside a separate surface instead of stacking duplicate rows.
        children[3] = builtin.Component{
            meta = { class = "marangg-cargo-range-confirmation" },
            layout = builtin.BoxLayout{
                meta = { class = "marangg-cargo-range-confirm-content" },
                orientation = builtin.type.Orientation.Vertical,
                children = {
                    builtin.TextView{ meta = { class = "marangg-cargo-range-confirm-title" }, text = maintenance and translate("Update maintenance coverage?") or passenger and translate("Update passenger stations?") or translate("Update cargo stations?") },
                    builtin.TextView{ text = choice.count == 0 and translate("No existing stations need this change.")
                        or (maintenance and string.format(translate("Set %d maintenance construction(s) to %.2fx.\nPassenger and cargo coverage are unchanged."), choice.count, choice.value)
                        or passenger and string.format(translate("Set %d passenger station(s) to %.2fx.\nIncludes shared harbour, airport/airfield and helicopter coverage for passengers and cargo.\nCargo-only stations and mixed trains stay unchanged."), choice.count, choice.value)
                        or string.format(translate("Set %d cargo station(s) to %.2fx.\nMixed stations: %s."), choice.count, choice.value, choice.mixed and translate("included") or translate("excluded"))) },
                    buttons,
                },
            },
        }
    end
    if not s.busy and #(s.undoEntries or {}) > 0 then
        children[#children + 1] = builtin.Button{
            meta = { class = "marangg-cargo-range-action" .. extraClass, tooltip = range.formatTooltip(translate("Restore station ranges from the last Apply to all. Later manual station changes are preserved.")) },
            content = builtin.TextView{ text = translate("Undo last Apply to all") },
            onClick = function() send(true, range.undoEvent) end,
        }
    end
    if statusText then
        children[#children + 1] = builtin.TextView{ text = statusText }
    end
    if passenger and nativeParam and (nativeParam.scriptParam.tooltip == range.sharedHarbourTooltip or nativeParam.scriptParam.tooltip == translate(range.sharedHarbourTooltip) or nativeParam.scriptParam.tooltip == range.formatTooltip(translate(range.sharedHarbourTooltip))) then
        children[#children + 1] = builtin.TextView{ text = translate("Shared harbour range: passengers and cargo.") }
    end
    return builtin.BoxLayout{
        meta = { class = classes },
        orientation = builtin.type.Orientation.Vertical,
        children = children,
    }, flush
end

local function buildMixedControls(nativeParam)
    local selected = react.useState(range.getIncludeMixed() and 1 or 0)
    range.liveMixedSelection = selected:old() == 1
    local alive = react.useRef(true)
    local native = react.useRef(nativeParam)
    native:set(nativeParam)
    local pending = react.useRef({ value = selected:old(), awaiting = false, queued = false })
    local previewQueued = react.useRef(false)
    local syncPreview = function(value)
        local param = native:get()
        if not param or param.currentValue == value or previewQueued:get() then return end
        previewQueued:set(true)
        react.enqueueJoin(function()
            previewQueued:set(false)
            local active = native:get()
            local latest = pending:get().value
            if alive:get() and active and active.currentValue ~= latest then active.onValueChange(latest) end
        end, "Cargo range mixed preview")
    end
    react.onUnmount(function() alive:set(false); native:set(nil); range.liveMixedSelection = nil end)
    react.onStepTimer(function()
        local actual = range.getIncludeMixed() and 1 or 0
        local p = pending:get()
        if not p.awaiting or actual == p.value then
            p.awaiting = false
            p.value = actual
            if selected:old() ~= actual then selected:set(actual) end
            syncPreview(actual)
        end
    end, 0.1, false)
    return builtin.BoxLayout{
        meta = { class = "marangg-cargo-range-mixed" },
        orientation = builtin.type.Orientation.Vertical,
        children = { builtin.CheckBox{
            label = translate(range.mixedLabel), value = selected:old(),
            meta = { tooltip = range.formatTooltip(translate("Mixed train/road stations: changes cargo and passenger coverage together.")) },
            onValueChange = function(value)
                if value ~= 0 and value ~= 1 then return end
                local p = pending:get()
                p.value = value
                p.awaiting = true
                selected:set(value)
                range.liveMixedSelection = value == 1
                syncPreview(value)
                if p.queued then return end
                p.queued = true
                react.enqueueJoin(function()
                    p.queued = false
                    send(p.value == 1, range.mixedEvent)
                end, "Cargo range mixed setting")
            end,
        } },
    }
end

local function passengerTemplate(definition)
    if range.passengerTemplateKind(definition.resName) then return true end
    -- The six shipped harbour metaconstructions have no passenger menu filter,
    -- but createTemplateFn places dual-use passenger piers. Cargo conversion is edited
    -- through the existing station card after modules have been changed.
    if type(definition.resName) == "string"
        and definition.resName:match("/stations/water/harbor_modular_era_[abc]_[a-z]+%.metacon$") then
        return true
    end
    local passenger, cargo = false, false
    for _, category in ipairs((definition.menuCategory or {}).categories or {}) do
        for _, filter in ipairs(category.filterCategories or {}) do
            passenger = passenger or filter == "passenger"
            cargo = cargo or filter == "cargo"
        end
    end
    if passenger or cargo then return passenger and not cargo end
    -- Rail templates do not have passenger/cargo menu filters. Their shipped
    -- station HUD configuration explicitly distinguishes the two instead.
    if not definition.resName or not definition.constructionTemplate
        or definition.constructionTemplate < 0 then return false end
    local index = api.res.constructionRep.find(definition.resName)
    if not index or index < 0 then return false end
    local desc = api.res.constructionRep.get(index)
    if not desc or not desc.updateScript
        or not range.isRailScript(desc.updateScript.fileName, definition.resName) then return false end
    local templates = desc.constructionTemplates_native
    if not templates or definition.constructionTemplate >= templates:size() then return false end
    local template = templates:at(definition.constructionTemplate + 1)
    local config = template and template.configureHudIconsScript
    return config and config.params and config.params.cargo == false or false
end

local function installToolbar(InlineControls, MixedControls)
    local constructionUtil = ug_require "::/gui/construction/construction_react_util.tl"
    if not constructionUtil.maranggCargoRangeDefinitionsInstalled then
        local originalDefinitions = constructionUtil.getConstructionDefinitions
        constructionUtil.getConstructionDefinitions = function(...)
            local definitions = originalDefinitions(...)
            for _, definition in ipairs(definitions) do
                local params, cargoParam, passengerParam, mixedParam, maintenanceParam = {}, nil, nil, nil, nil
                for _, param in ipairs(definition.params or {}) do
                    if param.key == range.param then cargoParam = param
                    elseif param.key == range.passengerParam then passengerParam = param
                    elseif param.key == range.mixedParam then mixedParam = param
                    elseif param.key == range.maintenanceParam then maintenanceParam = param
                    else params[#params + 1] = param end
                end
                local passenger = passengerTemplate(definition)
                local depot = range.isMaintenanceTemplate(definition.resName)
                local activeParam = depot and maintenanceParam or passenger and passengerParam or cargoParam
                if passenger then activeParam = passengerParam end
                if activeParam then
                    activeParam.name = translate(depot and range.maintenanceLabel or passenger and range.passengerLabel or range.label)
                    if passenger and type(definition.resName) == "string"
                        and definition.resName:match("/stations/water/harbor_modular_era_[abc]_[a-z]+%.metacon$") then
                        activeParam.tooltip = translate(range.sharedHarbourTooltip)
                    end
                    -- Place below Underground and initialise from this save.
                    activeParam.defaultIndex = math.floor(range.getMultiplier(depot and "maintenance" or passenger and "passenger" or "cargo") * 4)
                    if range.passengerTemplateKind(definition.resName) == "air" then
                        activeParam.name = translate(range.airLabel)
                        activeParam.tooltip = translate(range.sharedAirTooltip)
                    end
                    if range.passengerTemplateKind(definition.resName) == "helicopter" then
                        activeParam.name = translate(range.helicopterLabel)
                        activeParam.tooltip = translate(range.sharedHelicopterTooltip)
                    end
                    activeParam.preserveValueInAllCategories = true
                    params[#params + 1] = activeParam
                    if mixedParam and not passenger and not depot then
                        mixedParam.defaultIndex = range.getIncludeMixed() and 2 or 1
                        mixedParam.preserveValueInAllCategories = true
                        params[#params + 1] = mixedParam
                    end
                end
                if maintenanceParam and not depot then
                    maintenanceParam.name = translate(range.hangarLabel)
                    maintenanceParam.defaultIndex = math.floor(range.getMultiplier("maintenance") * 4)
                    maintenanceParam.preserveValueInAllCategories = true
                    params[#params + 1] = maintenanceParam
                end
                if cargoParam or passengerParam or mixedParam or maintenanceParam then
                    for _, param in ipairs(params) do
                        if (range.scopeForParam(param) or param.key == range.mixedParam) and param.tooltip then
                            param.tooltip = range.formatTooltip(param.tooltip)
                        end
                    end
                    definition.params = params
                end
            end
            return definitions
        end
        constructionUtil.maranggCargoRangeDefinitionsInstalled = true
    end
    if not constructionUtil.maranggCargoRangeActionsInstalled then
        local originalActionParams = constructionUtil.getActionParams
        constructionUtil.getActionParams = function(definition, params, repository, gamepad, refParams, entity, notifications, refSublist)
            local activeKey
            for _, param in ipairs(definition and definition.params or {}) do
                if param.key == range.param or param.key == range.passengerParam or param.key == range.maintenanceParam then activeKey = param.key; break end
            end
            local injected = false
            local nativeRef = refSublist
            if activeKey and not api.gui.game.isMapEditor() and refSublist then
                -- Present the existing range control under the native optional
                -- O/P parameter key. Preserve its real index and stored key.
                nativeRef = {
                    hasExpired = function() return refSublist:hasExpired() end,
                    get = function()
                        local value = refSublist:get()
                        if not value then return nil end
                        return {
                            getIdentity = function() return value:getIdentity() end,
                            getApi = function()
                                local original = value:getApi()
                                if not original then return nil end
                                local canAlias = original.getParamByKey("constructOpt56") == nil
                                    and original.getParamByKey(activeKey) ~= nil
                                if not canAlias then return original end
                                injected = true
                                return setmetatable({
                                    getParamByKey = function(key)
                                        return original.getParamByKey(key == "constructOpt56" and activeKey or key)
                                    end,
                                    isParamActive = function(key)
                                        return original.isParamActive(key == "constructOpt56" and activeKey or key)
                                    end,
                                }, {__index = original})
                            end,
                        }
                    end,
                }
            end
            local result = originalActionParams(definition, params, repository, gamepad, refParams, entity, notifications, nativeRef)
            local action = result and result.constructionActionParams
            local inputs = action and action.inputActions or {}
            local ownsBinding = injected and inputs.constructOpt5 == "constructOpt56"
                and inputs.constructOpt6 == "constructOpt56"
            range.shortcutsBlocked = not ownsBinding
            if not ownsBinding then return result end
            -- The game's native binder owns the prompt/action classification.
            -- Route its presses through the same live slider path to save the
            -- placement default and coalesce rapid input.
            local originalHandler = action.inputActionsHandler
            action.inputActionsHandler = function(id)
                if id == "constructOpt5" or id == "constructOpt6" then
                    react.enqueueJoin(function()
                        react.fireEvent(nil, range.shortcutEvent, id == "constructOpt6" and 1 or -1)
                    end, "Cargo range native shortcut")
                elseif originalHandler then originalHandler(id) end
            end
            return result
        end
        constructionUtil.maranggCargoRangeActionsInstalled = true
    end
    local scriptParams = ug_require "::/gui/main/script_param_util.tl"
    scriptParams.maranggCargoRangeInlineRecipe = InlineControls
    scriptParams.maranggCargoRangeMixedRecipe = MixedControls
    if scriptParams.maranggCargoRangeInlineInstalled then return end
    local original = scriptParams.buildScriptParamCompSimple
    scriptParams.buildScriptParamCompSimple = function(param)
        -- Replace only our native construction parameter's presentation. Its
        -- callback updates the real builder input, not merely the slider label.
        if react.getCurrentRecipeName() == "ConstructionParam" and param.scriptParam
            and (param.scriptParam.key == range.mixedParam or param.scriptParam.name == range.mixedLabel or param.scriptParam.name == translate(range.mixedLabel)) and param.scriptParam.numbers
            and #param.scriptParam.numbers == 2 and not api.gui.game.isMapEditor() then
            return builtin.Component{ layout = builtin.BoxLayout{
                orientation = builtin.type.Orientation.Vertical,
                children = { scriptParams.maranggCargoRangeMixedRecipe{ nativeParam = param } },
            } }
        end
        if react.getCurrentRecipeName() ~= "ConstructionParam"
            or not param.scriptParam or not range.scopeForParam(param.scriptParam)
            or not param.scriptParam.numbers or #param.scriptParam.numbers ~= range.steps
            or api.gui.game.isMapEditor() then
            return original(param)
        end
        return builtin.Component{
            layout = builtin.BoxLayout{
                orientation = builtin.type.Orientation.Vertical,
                children = { scriptParams.maranggCargoRangeInlineRecipe{
                    meta = { class = "marangg-cargo-range-shortcut-owner" .. (range.scopeForParam(param.scriptParam) == "passenger" and ", marangg-passenger-range" or range.scopeForParam(param.scriptParam) == "maintenance" and (param.scriptParam.name == translate(range.hangarLabel) and ", marangg-maintenance-range-no-shortcuts" or ", marangg-maintenance-range") or "") }, nativeParam = param,
                } },
            },
        }
    end
    scriptParams.maranggCargoRangeInlineInstalled = true
end

function data()
    local InlineControls = react.RegisterRecipe("CargoRangeInlineControls", function(params)
        local controls = buildControls(params and params.nativeParam)
        return controls
    end)
    local MixedControls = react.RegisterRecipe("CargoRangeMixedControls", function(params)
        return buildMixedControls(params and params.nativeParam)
    end)
    installToolbar(InlineControls, MixedControls)
    -- Keep the plugin entry point to install the construction hooks. It has
    -- no visible HUD control and does not register a separate window.
    local Bootstrap = react.RegisterPluginRecipe(modArea.MainModButtonAreaExtension, "CargoRangeToolbarBootstrap", function()
        return nil
    end)
    return { CargoRangeButton = Bootstrap, CargoRangeInline = InlineControls, CargoRangeMixed = MixedControls }
end
