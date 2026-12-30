local translate = _
local range = {}
range.id = "gabri_cargo_catchment_1"
range.script = range.id .. "::/live_range.gs"
range.event = "CargoRangeSetMultiplier"
range.shortcutEvent = "CargoRangeConstructionShortcut"
range.default = 2
range.param = "maranggCargoRangeMultiplier"
range.label = "Cargo range"
range.mixedParam = "maranggCargoRangeIncludeMixed"
range.mixedLabel = "Include mixed stations"
range.mixedEvent = "CargoRangeSetIncludeMixed"
range.applyEvent = "CargoRangeApplyToAll"
range.singleEvent = "CargoRangeSetStation"
range.undoEvent = "CargoRangeUndoLastApply"
range.parameterVersion = 4
range.passengerParam = "maranggPassengerRangeMultiplier"
range.passengerLabel = "Passenger range"
range.airLabel = "Airport range - passengers and cargo"
range.helicopterLabel = "Helicopter range - passengers and cargo"
range.passengerEvent = "PassengerRangeSetMultiplier"
range.passengerDefault = 1
range.maintenanceParam = "maranggMaintenanceRangeMultiplier"
range.maintenanceLabel = "Maintenance range"
range.hangarLabel = "Hangar maintenance range"
range.maintenanceEvent = "MaintenanceRangeSetMultiplier"
range.min = 0.25
range.max = 10
range.steps = range.max * 4
range.sharedHarbourTooltip = "Shared harbour range: changes coverage for both passengers and cargo. Uses Passenger range settings and Reset to 1x."
range.sharedAirTooltip = "Airport range: changes coverage for both passengers and cargo. Uses Passenger range settings and Reset to 1x. Hangar maintenance coverage is unchanged."
range.sharedHelicopterTooltip = "Helicopter range: changes coverage for both passengers and cargo. Uses Passenger range settings and Reset to 1x. Hangar maintenance coverage is unchanged."

-- Native meta tooltips do not support stylesheet wrapping (font_scaling.css).
-- Supply line breaks ourselves, keeping words and UTF-8 characters intact.
function range.formatTooltip(text)
    local lines = {}
    for paragraph in (text .. "\n"):gmatch("(.-)\n") do
        local line, width = "", 0
        -- %s uses the host C locale and can match a byte inside UTF-8.
        for word in paragraph:gmatch("[^ \t\r\v\f]+") do
            local pieces, piece, used = {}, "", 0
            -- TF3's UI sandbox has no global utf8 library. Match complete
            -- encoded characters with string patterns instead of decoding and
            -- rebuilding them through APIs unavailable in the actual game.
            for character in word:gmatch("[^\128-\191][\128-\191]*") do
                local first, second, third = character:byte(1, 3)
                local wide = first >= 0xF0 or (first >= 0xE0 and third
                    and (first - 0xE0) * 4096 + (second - 0x80) * 64 + third - 0x80 >= 0x2E80)
                local cost = wide and 2 or 1
                if used + cost > 38 then
                    pieces[#pieces + 1] = {piece, used}
                    piece, used = "", 0
                end
                piece, used = piece .. character, used + cost
            end
            pieces[#pieces + 1] = {piece, used}
            for index, part in ipairs(pieces) do
                local space = line ~= "" and index == 1 and " " or ""
                if width + #space + part[2] > 38 then
                    lines[#lines + 1] = line
                    line, width, space = "", 0, ""
                end
                line, width = line .. space .. part[1], width + #space + part[2]
                if index < #pieces then
                    lines[#lines + 1] = line
                    line, width = "", 0
                end
            end
        end
        lines[#lines + 1] = line
    end
    return table.concat(lines, "\n")
end

function range.isPassengerLabel(label)
    return label == range.passengerLabel or label == range.airLabel or label == range.helicopterLabel
        or label == translate(range.passengerLabel) or label == translate(range.airLabel) or label == translate(range.helicopterLabel)
end

-- Scope is determined by the saved key, never by the translated label.
function range.scopeForParam(param)
    if param.key == range.maintenanceParam then return "maintenance" end
    if param.key == range.passengerParam then return "passenger" end
    if param.key == range.param then return "cargo" end
    -- Older GUI wrappers may omit the key; accept their labels too.
    if param.name == range.maintenanceLabel or param.name == range.hangarLabel
        or param.name == translate(range.maintenanceLabel) or param.name == translate(range.hangarLabel) then return "maintenance" end
    if range.isPassengerLabel(param.name) then return "passenger" end
    if param.name == range.label or param.name == translate(range.label) then return "cargo" end
    return nil
end

function range.paramFor(scope)
    if scope == "maintenance" then return range.maintenanceParam end
    return scope == "passenger" and range.passengerParam or range.param
end

function range.defaultFor(scope)
    return (scope == nil or scope == "cargo") and range.default or 1
end

function range.valid(value)
    return type(value) == "number" and value == value and value >= range.min and value <= range.max
end

function range.snap(value)
    if not range.valid(value) then return nil end
    return math.floor(value * 4 + 0.5) / 4
end

-- UI and game scripts can read the saved setting. Construction workers must
-- receive it through params instead: changing game-script state alone does not
-- change the construction builder's inputs or invalidate its cached preview.
function range.readState()
    if not api or not api.engine then return {} end
    local entity = api.engine.system.gameScriptSystem.getEntityForGameScript(range.script)
    if not entity or entity < 0 then return {} end
    local component = api.engine.getComponent(entity, api.type.ComponentType.GAME_SCRIPT)
    return component and component.state or {}
end

function range.getMultiplier(scope)
    local state = range.readState()
    local value = state.multiplier
    if scope == "passenger" then value = state.passengerMultiplier
    elseif scope == "maintenance" then value = state.maintenanceMultiplier end
    return range.snap(value) or range.defaultFor(scope)
end

function range.getIncludeMixed()
    return range.readState().includeMixed == true
end

function range.getSelectedMixed()
    if range.liveMixedSelection ~= nil then return range.liveMixedSelection end
    return range.getIncludeMixed()
end

function range.mixedFromParams(params)
    return params and params[range.mixedParam] == 1 or false
end

function range.fromParams(params, scope)
    return range.snap(params and params[range.paramFor(scope)]) or range.defaultFor(scope)
end

function range.withMultiplier(params, multiplier, includeMixed, scope)
    local seen = {}
    local function copy(value)
        if type(value) ~= "table" then return value end
        if seen[value] then return seen[value] end
        local result = {}
        seen[value] = result
        for key, child in pairs(value) do result[key] = copy(child) end
        return result
    end
    local result = copy(params or {})
    result[range.paramFor(scope)] = assert(range.snap(multiplier), "Invalid station range")
    if (scope == nil or scope == "cargo") and includeMixed ~= nil then result[range.mixedParam] = includeMixed and 1 or 0 end
    return result
end

function range.makeParam(scope)
    local values, numbers = {}, {}
    for step = 1, range.steps do
        numbers[#numbers + 1] = step / 4
        values[#values + 1] = string.format("%.2fx", step / 4)
    end
    return {
        key = range.paramFor(scope), name = translate(scope == "maintenance" and range.maintenanceLabel or scope == "passenger" and range.passengerLabel or range.label),
        tooltip = translate(scope == "maintenance" and "Service radius only. Repair capacity, costs and passenger/cargo coverage are unchanged." or "Range for the station being placed. Existing stations keep their own range unless you choose Apply to all stations."),
        values = values, numbers = numbers, defaultIndex = range.defaultFor(scope) * 4,
        uiType = "Slider", location = "Toolbar", displayMode = "Vertical",
        group = "maranggCargoRange", yearFrom = 0, yearTo = 0,
        postConstructionModifiable = false,
    }
end

function range.makeMixedParam()
    return {
        key = range.mixedParam, name = translate(range.mixedLabel),
        tooltip = translate("Mixed train/road stations: changes cargo and passenger coverage together."),
        values = {translate("Off"), translate("On")}, numbers = {0, 1}, defaultIndex = 1,
        uiType = "ComboBox", location = "Toolbar", displayMode = "Vertical",
        group = "maranggCargoRange", yearFrom = 0, yearTo = 0,
        postConstructionModifiable = false,
    }
end

local maintenanceScripts = {
    ["/depots/rail/rail_depot.script"] = true,
    ["/depots/rail/rail_maint_station.script"] = true,
    ["/depots/road/road_depot/road_depot.script"] = true,
    ["/depots/road/tram_depot/tram_depot.script"] = true,
    ["/depots/road/road_maint_station.script"] = true,
    ["/depots/water/water_depot.script"] = true,
    ["/depots/water/water_maint_station.script"] = true,
}
local supported = {
    ["/stations/rail/modular_station/modular_station.script"] = true,
    -- Explicit adapter for HugeDragonYK's installed Elevated Curved Train Station.
    -- Its dual-use rail/road circles use the existing cargo mixed-station opt-in.
    ["/stations/rail/uep3_b06c_elevated_curve_train_station.script"] = true,
    ["/stations/street/modular_street_station/modular_terminal.script"] = true,
    ["/stations/street/underground_freight/underground_freight.script"] = true,
    ["/stations/water/harbor_modular.script"] = true,
    ["/stations/air/airfield.script"] = true,
    ["/stations/air/airport.script"] = true,
    ["/stations/air/helipad/helipad.script"] = true,
    ["/stations/air/heliport/heliport.script"] = true,
    ["/stations/street/underground_station/underground_station.script"] = true,
}

function range.supportsScript(path, owner)
    if type(path) ~= "string" then return false end
    if not path:find("::", 1, true) and path:sub(1, 1) ~= "/" and type(owner) == "string" then
        path = (owner:match("^(.*[/\\])") or "") .. path
    end
    path = path:gsub("\\", "/")
    path = path:gsub("^.-::", ""):gsub("@.*$", ""):gsub("%.lua$", "")
    return supported[path] == true or maintenanceScripts[path] == true, path
end

function range.isDepotScript(path, owner)
    local _, normalized = range.supportsScript(path, owner)
    return maintenanceScripts[normalized] == true
end

function range.isMaintenanceScript(path, owner)
    local eligible, normalized = range.supportsScript(path, owner)
    return range.isDepotScript(path, owner) or range.isAirScript(path, owner)
        or (eligible and normalized == "/stations/air/heliport/heliport.script")
end

function range.isMaintenanceTemplate(path)
    return type(path) == "string" and path:gsub("\\", "/"):gsub("^.-::", ""):match("^/depots/") ~= nil
end

function range.isRailScript(path, owner)
    local supportedScript, normalized = range.supportsScript(path, owner)
    return supportedScript and (normalized == "/stations/rail/modular_station/modular_station.script"
        or normalized == "/stations/rail/uep3_b06c_elevated_curve_train_station.script")
end

function range.isWaterScript(path, owner)
    local supportedScript, normalized = range.supportsScript(path, owner)
    return supportedScript and normalized == "/stations/water/harbor_modular.script"
end

function range.isStreetScript(path, owner)
    local eligible, normalized = range.supportsScript(path, owner)
    return eligible and (normalized == "/stations/street/modular_street_station/modular_terminal.script"
        or normalized == "/stations/street/underground_freight/underground_freight.script")
end

function range.supportsMixed(path, owner)
    return range.isRailScript(path, owner) or range.isStreetScript(path, owner)
end

function range.isAirScript(path, owner)
    local eligible, normalized = range.supportsScript(path, owner)
    return eligible and (normalized == "/stations/air/airport.script"
        or normalized == "/stations/air/airfield.script")
end

function range.isUndergroundScript(path, owner)
    local eligible, normalized = range.supportsScript(path, owner)
    return eligible and normalized == "/stations/street/underground_station/underground_station.script"
end

function range.isHelicopterScript(path, owner)
    local eligible, normalized = range.supportsScript(path, owner)
    return eligible and (normalized == "/stations/air/helipad/helipad.script"
        or normalized == "/stations/air/heliport/heliport.script")
end

-- Base air templates share passenger/cargo terminals, and use the passenger
-- setting with its normal 1x default. Classify their toolbar before menu filters.
function range.passengerTemplateKind(path)
    if type(path) ~= "string" then return nil end
    path = path:gsub("\\", "/"):gsub("^.-::", ""):gsub("%.lua$", "")
    if path == "/stations/air/airport.con" or path == "/stations/air/airfield.con"
        or path == "/stations/air/airport1950.metacon" or path == "/stations/air/airport1980.metacon"
        or path:match("^/stations/air/airfield_era_[abc]%.metacon$") then return "air" end
    if path == "/stations/street/underground_station/underground_station.con" then return "underground" end
    if path == "/stations/air/helipad.con" or path == "/stations/air/heliport.con" then return "helicopter" end
    return nil
end

-- Compiled engine terminals use load/unload flags rather than the construction
-- script's cargo/passengers fields. The existing script guard still decides
-- which individual circles may be scaled.
function range.hasCargoStation(construction, includeMixed)
    for _, entity in ipairs(construction.stations or {}) do
        local station = api.engine.getComponent(entity, api.type.ComponentType.STATION)
        local any, eligible, hasCargo = false, station ~= nil, false
        for _, terminal in ipairs(station and station.terminals or {}) do
            any = true
            local cargo = terminal.cargoLoad or terminal.cargoUnload
            local passenger = terminal.passengersLoad or terminal.passengersUnload
            hasCargo = hasCargo or cargo
            if (not cargo and not (includeMixed and passenger))
                or (passenger and not includeMixed) then
                eligible = false
            end
        end
        if any and eligible and hasCargo then return true end
    end
    return false
end

-- Mixed train/road terminals belong to the cargo opt-in. Base harbour piers are dual-use;
-- when every terminal serves passengers, their shared radius uses passenger settings.
function range.hasPassengerStation(construction, allowSharedHarbour)
    local hasPassenger = false
    for _, entity in ipairs(construction.stations or {}) do
        local station = api.engine.getComponent(entity, api.type.ComponentType.STATION)
        if not station or #(station.terminals or {}) == 0 then return false end
        for _, terminal in ipairs(station.terminals) do
            if (terminal.cargoLoad or terminal.cargoUnload) and not allowSharedHarbour then return false end
            if not (terminal.passengersLoad or terminal.passengersUnload) then return false end
            hasPassenger = true
        end
    end
    return hasPassenger
end

function range.isRefreshable(entity, includeMixed, scope)
    local construction = api.engine.getComponent(entity, api.type.ComponentType.CONSTRUCTION)
    if not construction then return false end
    local index = api.res.constructionRep.find(construction.fileName)
    if not index or index < 0 then return false end
    local desc = api.res.constructionRep.get(index)
    if not desc or not desc.updateScript or not range.supportsScript(desc.updateScript.fileName, construction.fileName) then return false end
    if scope == "maintenance" then
        return range.isMaintenanceScript(desc.updateScript.fileName, construction.fileName)
            and #(construction.depots or {}) > 0
    end
    if scope == "passenger" then
        return range.hasPassengerStation(construction, range.isWaterScript(desc.updateScript.fileName, construction.fileName)
            or range.isAirScript(desc.updateScript.fileName, construction.fileName)
            or range.isHelicopterScript(desc.updateScript.fileName, construction.fileName))
    end
    -- Include previously opted-in mixed stations when switching OFF, so their
    -- shared passenger/cargo coverage returns to normal.
    local allowMixed = range.supportsMixed(desc.updateScript.fileName, construction.fileName)
        and (includeMixed == true or range.mixedFromParams(construction.params))
    return range.hasCargoStation(construction, allowMixed)
end

function range.needsChange(construction, multiplier, includeMixed, scope)
    local params = construction and construction.params or {}
    local index = construction and api.res.constructionRep.find(construction.fileName)
    local desc = index and index >= 0 and api.res.constructionRep.get(index)
    local mixedSupported = desc and desc.updateScript and range.supportsMixed(desc.updateScript.fileName, construction.fileName)
    -- Missing passenger inputs mean normal 1x; upgrades do not rebuild them.
    if scope == "passenger" or scope == "maintenance" then return range.fromParams(params, scope) ~= multiplier end
    return not range.valid(params[range.param])
        or range.fromParams(params) ~= multiplier
        or (mixedSupported and range.mixedFromParams(params) ~= (includeMixed == true))
end

function range.collectTargets(multiplier, includeMixed, missingOnly, scope)
    local result = {}
    if not range.snap(multiplier) then return result end
    for _, entity in ipairs(api.engine.getEntitiesWithComponent(api.type.ComponentType.CONSTRUCTION)) do
        local construction = api.engine.getComponent(entity, api.type.ComponentType.CONSTRUCTION)
        local missing = construction and not range.valid((construction.params or {})[range.paramFor(scope)])
        if (not missingOnly or missing) and range.isRefreshable(entity, includeMixed, scope)
            and (missingOnly or range.needsChange(construction, multiplier, includeMixed, scope)) then
            result[#result + 1] = entity
        end
    end
    table.sort(result)
    return result
end

function range.countTargets(multiplier, includeMixed, scope)
    return #range.collectTargets(multiplier, includeMixed, false, scope)
end

function range.getMaintenanceTarget(entity)
    if not range.isRefreshable(entity, false, "maintenance") then return {} end
    local construction = api.engine.getComponent(entity, api.type.ComponentType.CONSTRUCTION)
    return {{entity=entity, kind="Maintenance", scope="maintenance", includeMixed=false,
        multiplier=range.fromParams(construction.params, "maintenance")}}
end

function range.resolveStation(entry)
    if api.engine.getComponent(entry.entity, api.type.ComponentType.CONSTRUCTION) then return entry.entity end
    for _, station in ipairs(entry.stations or {}) do
        local entity = api.engine.system.streetConnectorSystem.getConstructionEntityForStation(station)
        if entity and entity >= 0 and api.engine.getComponent(entity, api.type.ComponentType.CONSTRUCTION) then return entity end
    end
    for _, depot in ipairs(entry.depots or {}) do
        local entity = api.engine.system.streetConnectorSystem.getConstructionEntityForDepot(depot)
        if entity and entity >= 0 and api.engine.getComponent(entity, api.type.ComponentType.CONSTRUCTION) then return entity end
    end
    return nil
end

function range.getStationGroupTargets(groupEntity)
    local group = api.engine.getComponent(groupEntity, api.type.ComponentType.STATION_GROUP)
    local result, seen = {}, {}
    for _, station in ipairs(group and group.stations or {}) do
        local entity = api.engine.system.streetConnectorSystem.getConstructionEntityForStation(station)
        local passenger = entity and entity >= 0 and range.isRefreshable(entity, false, "passenger")
        local scope = passenger and "passenger" or "cargo"
        if entity and entity >= 0 and not seen[entity] and range.isRefreshable(entity, true, scope) then
            seen[entity] = true
            local construction = api.engine.getComponent(entity, api.type.ComponentType.CONSTRUCTION)
            local index = api.res.constructionRep.find(construction.fileName)
            local desc = index and index >= 0 and api.res.constructionRep.get(index)
            local script = desc and desc.updateScript and desc.updateScript.fileName
            local sharedHarbour = passenger and range.isWaterScript(script, construction.fileName)
                and range.hasCargoStation(construction, true)
            local sharedAir = passenger and range.isAirScript(script, construction.fileName)
                and range.hasCargoStation(construction, true)
            local helicopter = range.isHelicopterScript(script, construction.fileName)
            local kind = range.isRailScript(script, construction.fileName) and "Train station"
                or (range.isAirScript(script, construction.fileName) and "Airport/airfield")
                or (helicopter and "Helicopter station")
                or (range.isUndergroundScript(script, construction.fileName) and "Underground station")
                or (range.isWaterScript(script, construction.fileName) and (sharedHarbour and "Shared harbour" or passenger and "Passenger harbour" or "Cargo harbour")
                or (passenger and "Bus/tram terminal" or "Truck terminal"))
            result[#result + 1] = {entity = entity, kind = kind, scope = scope, sharedHarbour = sharedHarbour, sharedAir = sharedAir, helicopter = helicopter,
                multiplier = range.fromParams(construction.params, scope),
                helicopterMaintenance = helicopter and range.isMaintenanceScript(script, construction.fileName)
                    and #(construction.depots or {}) > 0 and range.fromParams(construction.params, "maintenance") or nil,
                includeMixed = range.mixedFromParams(construction.params),
                rail = not passenger and range.isRailScript(script, construction.fileName),
                street = not passenger and range.isStreetScript(script, construction.fileName),
                requiresMixed = not passenger and range.supportsMixed(script, construction.fileName)
                    and not range.hasCargoStation(construction, false)}
        end
    end
    table.sort(result, function(a, b) return a.entity < b.entity end)
    return result
end

return range
