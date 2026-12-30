local translate = _
local react = ug_require "::/gui/main/react.lua"
local builtin = ug_require "::/gui/main/builtin.lua"
local engineReact = ug_require "::/gui/main/engine_react_util.tl"
local cards = ug_require "::/gui/main/content_card.tl"
local stationEow = ug_require "::/gui/entity_window/station_group/station_group_eow.script.tl"
local range = ug_require "gabri_cargo_catchment_1::/live_range.lua"

local function sendChoice(choice)
    react.enqueueJoin(function()
        api.cmd.sendCommand(api.cmd.makeScriptingSendEventCmd(range.script, range.id, range.singleEvent, choice))
    end, "Cargo range station update")
end

-- Target records contain scalar fields and are sorted by construction entity.
-- Compare values so polling does not redraw an unchanged panel.
local function sameTargets(a, b)
    if a == nil or b == nil then return a == b end
    if #a ~= #b then return false end
    for index = 1, #a do
        local left, right = a[index], b[index]
        for key, value in pairs(left) do
            if right[key] ~= value then return false end
        end
        for key, value in pairs(right) do
            if left[key] ~= value then return false end
        end
    end
    return true
end

function data()
    local Editor = react.RegisterRecipe("CargoRangeStationEditor", function(params)
        -- The parent owns polling; local slider changes never rescan the group.
        local targets = params.targets
        if #targets == 0 then return nil end
        local first = targets[1]
        local draft = react.useState({entity=first.entity, value=math.floor(first.multiplier * 4), mixed=first.includeMixed})
        local applying = react.useState(false)
        -- Show feedback on the click, before the simulation receives the event.
        -- Clear it only after that request was handled and its rebuild finished.
        react.onStepTimer(function()
            local request = applying:old()
            if not request then return end
            local current = range.readState()
            if (current.singleRequestSerial or 0) > request.serial and not current.busy then
                applying:set(false)
            end
        end, 0.1)
        local active = first
        for _, target in ipairs(targets) do
            if target.entity == draft:old().entity then active = target; break end
        end
        local selected = draft:old()
        if selected.entity ~= active.entity then
            selected = {entity=active.entity, value=math.floor(active.multiplier * 4), mixed=active.includeMixed}
        end
        local status = engineReact.useStepStateTimer(function()
            local s = range.readState()
            return string.format("%s|%s|%d|%d", tostring(s.busy), tostring(s.batchMode),
                #(s.failed or {}), s.unconfirmed or 0)
        end, 0.25)
        status:old()
        local state = range.readState()
        local children = {}
        if #targets > 1 then
            children[#children + 1] = builtin.TextView{ text = translate("Choose a station in this group:") }
            for index, target in ipairs(targets) do
                children[#children + 1] = builtin.Button{
                    meta = { class = target.entity == active.entity and "primary" or "secondary" },
                    content = builtin.TextView{ text = string.format("%s %d (%.2fx)", translate(target.kind), index, target.multiplier) },
                    onClick = function()
                        draft:set({entity=target.entity, value=math.floor(target.multiplier * 4), mixed=target.includeMixed})
                    end,
                }
            end
        end
        children[#children + 1] = builtin.TextView{
            text = string.format("%s: %.2fx", active.scope == "maintenance" and translate(range.maintenanceLabel) or active.helicopter and translate(range.helicopterLabel) or active.sharedAir and translate(range.airLabel) or translate(active.kind .. " range"), selected.value / 4),
        }
        children[#children + 1] = builtin.Slider{
            min = 1, max = range.steps, step = 1, pageStep = 4, horizontal = true,
            value = selected.value,
            onValueChange = function(value)
                draft:set({entity=active.entity, value=value, mixed=selected.mixed})
            end,
        }
        if active.sharedHarbour then
            children[#children + 1] = builtin.TextView{
                text = translate("Shared range for passengers and cargo. Uses Passenger range settings."),
            }
        end
        if active.sharedAir or active.helicopter then
            children[#children + 1] = builtin.TextView{
                text = translate("Shared range for passengers and cargo. Hangar maintenance coverage is unchanged."),
            }
        end
        if (active.rail or active.street) and active.scope ~= "passenger" then
            children[#children + 1] = builtin.CheckBox{
                label = translate("Include mixed stations"), value = selected.mixed and 1 or 0,
                meta = { tooltip = range.formatTooltip(translate("Mixed train/road stations: changes cargo and passenger coverage together.")) },
                onValueChange = function(value)
                    draft:set({entity=active.entity, value=selected.value, mixed=value == 1})
                end,
            }
        end
        if active.requiresMixed and not selected.mixed and not active.includeMixed then
            children[#children + 1] = builtin.TextView{
                text = translate("Enable Include mixed stations to change this station's shared cargo/passenger range."),
            }
        end
        local changed = active.multiplier ~= selected.value / 4 or active.includeMixed ~= selected.mixed
        local applicable = not active.requiresMixed or selected.mixed or active.includeMixed
        local waiting = applying:old() ~= false
        children[#children + 1] = builtin.Button{
            meta = { class = "primary", enabled = changed and applicable and not state.busy and not waiting },
            content = builtin.TextView{ text = waiting and translate("Applying...") or translate(active.scope == "maintenance" and "Apply to this depot" or "Apply to this station") },
            onClick = function()
                if not changed or not applicable or state.busy or applying:old() then return end
                applying:set({serial=range.readState().singleRequestSerial or 0})
                sendChoice({entity=active.entity, multiplier=selected.value / 4, includeMixed=selected.mixed, scope=active.scope})
            end,
        }
        if state.busy and state.batchMode == "single" then
            children[#children + 1] = builtin.TextView{ text = active.scope == "maintenance" and translate("Updating") or translate("Updating station...") }
        elseif state.batchMode == "single" and #(state.failed or {}) > 0 then
            children[#children + 1] = builtin.TextView{ text = translate(active.scope == "maintenance" and "Could not update this depot." or "Could not update this station.") }
        elseif state.batchMode == "single" and (state.unconfirmed or 0) > 0 then
            children[#children + 1] = builtin.TextView{ text = translate(active.scope == "maintenance" and "Depot update could not be confirmed." or "Station update could not be confirmed.") }
        end
        return builtin.BoxLayout{
            meta = { class = "marangg-cargo-station-editor" },
            orientation = builtin.type.Orientation.Vertical, children = children,
        }
    end)

    local Plugin = react.RegisterPluginRecipe(stationEow.StationGroupEowExtensionPoint,
        "CargoRangeStationGroupEditor", function(params)
            local targets = engineReact.useStepStateTimer(function()
                return range.getStationGroupTargets(params.entityId)
            end, 0.25, sameTargets):old()
            if #targets == 0 then return builtin.BoxLayout{} end
            -- Heliports combine the landing station and hangar in one building.
            -- Expose both independent scopes from its ordinary station window,
            -- reusing the parent's single poll and the existing editor recipe.
            local hangars = {}
            for _, target in ipairs(targets) do
                if target.helicopterMaintenance then
                    hangars[#hangars + 1] = {entity=target.entity, kind="Maintenance", scope="maintenance",
                        multiplier=target.helicopterMaintenance, includeMixed=false}
                end
            end
            if #hangars > 0 then
                return builtin.BoxLayout{ children = {
                    cards.ContentCard{
                        title = translate("Station range"), initialCalloutTextPermanent = "",
                        extraChildrenPermanent = { Editor{ targets = targets } },
                        hasPermanentFocusables = true, gameCtx = params.gameCtx,
                        showOnRightSide = params.showCalloutOnRightSide,
                    },
                    cards.ContentCard{
                        title = translate(range.hangarLabel), initialCalloutTextPermanent = "",
                        extraChildrenPermanent = { Editor{ targets = hangars } },
                        hasPermanentFocusables = true, gameCtx = params.gameCtx,
                        showOnRightSide = params.showCalloutOnRightSide,
                    },
                } }
            end
            return builtin.BoxLayout{
                child = cards.ContentCard{
                    title = translate("Station range"), initialCalloutTextPermanent = "",
                    extraChildrenPermanent = { Editor{ targets = targets } },
                    hasPermanentFocusables = true,
                    gameCtx = params.gameCtx,
                    showOnRightSide = params.showCalloutOnRightSide,
                },
            }
        end)
    local maintenanceEow = ug_require "::/gui/entity_window/maintenance_station/maintenance_station_eow.script.tl"
    local MaintenancePlugin = react.RegisterPluginRecipe(maintenanceEow.MaintenanceStationEowExtensionPoint,
        "CargoRangeMaintenanceEditor", function(params)
            local targets = engineReact.useStepStateTimer(function()
                -- The native window clears this field when Configure is unavailable.
                -- Resolve its depot subconstruction without changing that UI state.
                local entity = params.state and params.state.constructionEntity
                if not entity and params.entityId then
                    local ok, found = pcall(api.engine.system.streetConnectorSystem.getConstructionEntityForSubconstruction, params.entityId)
                    if ok and found and found >= 0 then entity = found end
                end
                return entity and range.getMaintenanceTarget(entity) or {}
            end, 0.25, sameTargets):old()
            if #targets == 0 then return builtin.BoxLayout{} end
            return builtin.BoxLayout{child=cards.ContentCard{
                title=translate("Maintenance range"), initialCalloutTextPermanent="",
                extraChildrenPermanent={Editor{targets=targets}}, hasPermanentFocusables=true,
                gameCtx=params.gameCtx, showOnRightSide=params.showCalloutOnRightSide,
            }}
        end)
    return { CargoRangeStationGroupEditor = Plugin, CargoRangeMaintenanceEditor = MaintenancePlugin }
end
