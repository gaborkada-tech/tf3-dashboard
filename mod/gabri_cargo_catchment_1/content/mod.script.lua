-- Scale completed eligible stations, never their shared module definitions.
local range = ug_require "gabri_cargo_catchment_1::/live_range.lua"

local function cargoOnly(station, includeMixed)
    if type(station) ~= "table" or type(station.terminals) ~= "table" then return false end
    local hasCargo = false
    -- Rail scripts also attach non-terminal flags to this array.
    for _, terminal in ipairs(station.terminals) do
        -- Unknown terminals stay excluded; mixed terminals require the opt-in.
        if type(terminal) ~= "table" then return false end
        if terminal.cargo == true then hasCargo = true
        elseif not (includeMixed and terminal.passengers == true) then return false end
        if terminal.passengers and not includeMixed then return false end
        for _, speed in pairs(terminal.cargoTransferSpeeds or {}) do
            local types = speed.cargoTypeSet
            if type(types) ~= "table" then return false end
            if types.cargoTypesIncluded or types.cargoTypesExcluded or types.cargoClassesExcluded then
                return false -- Custom cargo sets cannot safely be classified here.
            end
            for _, class in pairs(types.cargoClassesIncluded or {}) do
                if type(class) ~= "string" or (class == "PASSENGERS" and not includeMixed) then return false end
            end
        end
    end
    return hasCargo
end

local function passengerOnly(station, allowSharedHarbour)
    if type(station) ~= "table" or type(station.terminals) ~= "table" then return false end
    local any = false
    for _, terminal in ipairs(station.terminals) do
        if type(terminal) ~= "table" or terminal.passengers ~= true
            or (terminal.cargo and not allowSharedHarbour) then return false end
        any = true
        for _, speed in pairs(terminal.cargoTransferSpeeds or {}) do
            local types = speed.cargoTypeSet
            if type(types) ~= "table" or types.cargoTypesIncluded or types.cargoTypesExcluded
                or types.cargoClassesExcluded then return false end
            for _, class in pairs(types.cargoClassesIncluded or {}) do
                if class ~= "PASSENGERS" then return false end
            end
        end
    end
    return any
end

local function applyToResult(result, originals, multiplier, includeMixed, passengerMultiplier, sharedSupported, maintenanceMultiplier)
    local nodes, stations, areas, hasCargo = {}, {}, {}, false
    local function collect(node)
        if type(node) ~= "table" or nodes[node] then return end
        nodes[node] = true
        local station = node.station
        if type(station) == "table" then
            stations[#stations + 1] = station
            for _, terminal in ipairs(station.terminals or {}) do
                if type(terminal) == "table" and terminal.cargo then hasCargo = true end
            end
        end
        local depot = node.depot
        local area = type(depot) == "table" and depot.catchmentArea
        if type(area) == "table" then
            if originals[area] ~= nil then
                areas[area] = maintenanceMultiplier
            else
                -- Air module results can reference a shared captured definition.
                -- Copy both owners before scaling so the next construction starts
                -- from its native radius, and never compounds another depot's edit.
                local copy, circle = {}, {}
                for key, value in pairs(depot) do copy[key] = value end
                for key, value in pairs(area) do circle[key] = value end
                copy.catchmentArea = circle
                node.depot = copy
                areas[circle] = maintenanceMultiplier
            end
        end
        collect(node.cargoStation)
        collect(node.passengerStation)
        for _, sub in pairs(node.subconstructions or {}) do collect(sub) end
    end
    collect(result)
    -- Only supported base dual-use harbour/air layouts get this exception. A separate
    -- cargo-only terminal, unknown terminal or custom cargo set keeps the
    -- passenger side outside the shared-harbour rule.
    local sharedHarbour = sharedSupported and hasCargo and #stations > 0
    for _, station in ipairs(stations) do
        if not passengerOnly(station, true) then sharedHarbour = false end
    end
    for _, station in ipairs(stations) do
        local factor = 1
        if cargoOnly(station, includeMixed) then factor = multiplier
        elseif (not hasCargo and passengerOnly(station)) or sharedHarbour then factor = passengerMultiplier end
        for _, area in pairs(station.catchmentAreas or {}) do
            if type(area) == "table" then
                -- Conflicting owners of a shared circle keep its native radius.
                if areas[area] == nil then areas[area] = factor
                elseif areas[area] ~= factor then areas[area] = 1 end
            end
        end
    end
    for area, factor in pairs(areas) do
        if type(area.radius) == "number" and area.radius > 0 then
            if originals[area] == nil then originals[area] = area.radius end
            area.radius = originals[area] * factor
        end
    end
end

function data()
    return {
        runFn = function(captureParams, settings)
            local function addRangeParam(fileName, construction, script)
                if not script or not range.supportsScript(script.fileName, fileName) then return construction end
                construction.params = construction.params or {}
                local keys = {}
                for _, param in ipairs(construction.params) do
                    if param.key then keys[param.key] = true end
                end
                if range.isMaintenanceScript(script.fileName, fileName) and not keys[range.maintenanceParam] then
                    construction.params[#construction.params + 1] = range.makeParam("maintenance")
                end
                if range.isDepotScript(script.fileName, fileName) then return construction end
                if not keys[range.param] then construction.params[#construction.params + 1] = range.makeParam() end
                if not keys[range.passengerParam] then construction.params[#construction.params + 1] = range.makeParam("passenger") end
                if not keys[range.mixedParam] then construction.params[#construction.params + 1] = range.makeMixedParam() end
                return construction
            end
            addModifier("loadConstruction", function(fileName, construction)
                return addRangeParam(fileName, construction, construction.updateScript)
            end)
            addModifier("loadMetaConstruction", function(fileName, construction)
                -- Harbour templates forward their params to the child
                -- construction (the documented default when params is unset).
                return addRangeParam(fileName, construction, construction.createTemplateScript)
            end)
            addModifier("loadScript", function(fileName, script)
                if not range.supportsScript(fileName) or type(script.updateFn) ~= "function" then return script end
                local originalUpdate = script.updateFn
                script.updateFn = function(capture, params, ...)
                    local multiplier = range.fromParams(params)
                    local passengerMultiplier = range.fromParams(params, "passenger")
                    local maintenanceMultiplier = range.fromParams(params, "maintenance")
                    local includeMixed = range.supportsMixed(fileName) and range.mixedFromParams(params)
                    local sharedSupported = range.isWaterScript(fileName) or range.isAirScript(fileName) or range.isHelicopterScript(fileName)
                    local result = originalUpdate(capture, params, ...)
                    if type(result) ~= "table" then return result end
                    local originals = {}
                    local originalTerminate = result.terminateConstructionHook
                    -- Helicopter circles already exist in updateFn's result. Placement
                    -- previews must receive the scaled radii before finalization; the
                    -- termination pass below also handles modules without compounding.
                    if range.isHelicopterScript(fileName) then
                        applyToResult(result, originals, multiplier, includeMixed, passengerMultiplier, sharedSupported, maintenanceMultiplier)
                    end
                    if type(originalTerminate) == "function" then
                        -- Terminals and circles appear after all module updates.
                        result.terminateConstructionHook = function(...)
                            local returns = table.pack(originalTerminate(...))
                            applyToResult(result, originals, multiplier, includeMixed, passengerMultiplier, sharedSupported, maintenanceMultiplier)
                            return table.unpack(returns, 1, returns.n)
                        end
                    else
                        applyToResult(result, originals, multiplier, includeMixed, passengerMultiplier, sharedSupported, maintenanceMultiplier)
                    end
                    return result
                end
                return script
            end)
        end,
    }
end
