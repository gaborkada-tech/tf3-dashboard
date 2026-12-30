-- Diagnostic hook for the game's modular cargo-station update callback.
-- This does not alter the construction result; it only reports which placement
-- data and GUI APIs are available while the station preview is being updated.

local STATION_SCRIPT = "modular_station.script"
local STATION_MARKER = "advancedStationBuilder"
local wrapped = {}
local diagnosticCount = 0
local logged = false

local function describeTable(value)
    if type(value) ~= "table" then
        return "type=" .. type(value) .. ", value=" .. tostring(value)
    end

    local fields = {}
    for key, item in pairs(value) do
        local description = tostring(key) .. "=" .. type(item)
        if type(item) == "number" or type(item) == "string" or type(item) == "boolean" then
            description = description .. "(" .. tostring(item) .. ")"
        elseif type(item) == "table" then
            local nested = {}
            for nestedKey, nestedValue in pairs(item) do
                local nestedDescription = tostring(nestedKey) .. ":" .. type(nestedValue)
                if type(nestedValue) == "number" or type(nestedValue) == "string"
                    or type(nestedValue) == "boolean" then
                    nestedDescription = nestedDescription .. "=" .. tostring(nestedValue)
                end
                nested[#nested + 1] = nestedDescription
            end
            table.sort(nested)
            description = description .. "{" .. table.concat(nested, ",") .. "}"
        end
        fields[#fields + 1] = description
    end
    table.sort(fields)
    return "type=table {" .. table.concat(fields, ", ") .. "}"
end

local function describeMouse()
    local ok, mouse = pcall(function()
        return api.gui.mouse
    end)
    if not ok then
        return "api.gui.mouse access error: " .. tostring(mouse)
    end
    if mouse == nil then
        return "api.gui.mouse=nil"
    end

    local hasMethod = type(mouse.hasTerrainPosition) == "function"
    local getMethod = type(mouse.getTerrainPosition) == "function"
    local parts = {
        "mouse=available",
        "hasTerrainPosition=" .. tostring(hasMethod),
        "getTerrainPosition=" .. tostring(getMethod),
    }

    if hasMethod then
        local hasOk, hasValue = pcall(mouse.hasTerrainPosition)
        parts[#parts + 1] = "hasTerrainPosition()="
            .. (hasOk and tostring(hasValue) or ("ERROR:" .. tostring(hasValue)))
    end

    if getMethod then
        local posOk, pos = pcall(mouse.getTerrainPosition)
        if not posOk then
            parts[#parts + 1] = "getTerrainPosition()=ERROR:" .. tostring(pos)
        elseif pos == nil then
            parts[#parts + 1] = "getTerrainPosition()=nil"
        else
            local coordsOk, coords = pcall(function()
                return string.format("(%.3f, %.3f, %.3f)", pos.x, pos.y, pos.z)
            end)
            parts[#parts + 1] = "getTerrainPosition()="
                .. (coordsOk and coords or describeTable(pos))
        end
    end

    return table.concat(parts, ", ")
end

local function diagnose(captureParams, params, fileName)
    if diagnosticCount >= 5 then
        return
    end
    diagnosticCount = diagnosticCount + 1

    local ok, mouseInfo = pcall(describeMouse)
    if not ok then
        mouseInfo = "mouse diagnostic error: " .. tostring(mouseInfo)
    end

    print(string.format(
        "Intelligent Cargo Station: updateFn diagnostic %d/5; script=%s; captureParams=%s; params=%s; %s",
        diagnosticCount,
        tostring(fileName),
        describeTable(captureParams),
        describeTable(params),
        mouseInfo
    ))
end

local function wrap(fileName, scriptData)
    if type(scriptData) ~= "table" or type(scriptData.updateFn) ~= "function"
        or wrapped[scriptData] or not string.find(tostring(fileName), STATION_SCRIPT, 1, true) then
        return scriptData
    end

    local originalUpdateFn = scriptData.updateFn
    scriptData.updateFn = function(captureParams, params, ...)
        if type(params) == "table" and tonumber(params[STATION_MARKER]) == 1 then
            diagnose(captureParams, params, fileName)
        end
        return originalUpdateFn(captureParams, params, ...)
    end
    wrapped[scriptData] = true
    return scriptData
end

function data()
    return {
        runFn = function()
            if not logged then
                logged = true
                addModifier("loadScript", wrap)
                print("Intelligent Cargo Station Builder: modular station updateFn diagnostics enabled.")
            end
        end,
    }
end
