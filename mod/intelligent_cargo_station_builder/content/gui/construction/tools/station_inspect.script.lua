-- Post-build inspection tool. This is diagnostic only: it never changes the station.
local constructionReactUtil = ug_require "::/gui/construction/construction_react_util.tl"

local ops
local layout

local function loadModule(path)
    local ok, value = pcall(function() return ug_require(path) end)
    if ok and type(value) == "table" then return value end
    ok, value = pcall(function() return require(path) end)
    if ok and type(value) == "table" then return value end
    return nil
end

ops = loadModule("advanced_station_editor::/bg_editor/bg_ops.lua")
layout = loadModule("advanced_station_editor::/bg_editor/bg_layout.lua")

local function resolve(entity)
    if ops == nil then return nil end
    local ok, con = pcall(ops.toConstructionEntity, entity)
    if not ok or con == nil then return nil end
    local validOk, valid = pcall(ops.isEditableStation, con)
    if not validOk or not valid then return nil end
    return con
end

local function emit(message)
    if ops ~= nil and type(ops.logAlways) == "function" then
        local ok = pcall(ops.logAlways, "icsb-inspect-" .. tostring(message), message)
        if ok then return end
    end
    print(message)
end

local function resourceName(entry)
    if layout ~= nil and type(layout.entryName) == "function" then
        local ok, value = pcall(layout.entryName, entry)
        if ok and value ~= nil then return tostring(value) end
    end
    if type(entry) == "table" then return tostring(entry.name) end
    return tostring(entry)
end

local function inspect(entity)
    if ops == nil or layout == nil then
        emit("Intelligent Cargo Station: inspection unavailable; Advanced Station Editor modules could not be loaded.")
        return
    end

    local conEntity = resolve(entity)
    if conEntity == nil then
        emit("Intelligent Cargo Station: selected entity is not an editable modular station.")
        return
    end

    local ok, component = pcall(api.engine.getComponent, conEntity, api.type.ComponentType.CONSTRUCTION)
    if not ok or component == nil or type(component.params) ~= "table"
        or type(component.params.modules) ~= "table" then
        emit("Intelligent Cargo Station: selected station has no readable CONSTRUCTION.params.modules.")
        return
    end

    local params = component.params
    local modules = params.modules
    local width, exact = nil, false
    pcall(function() width, exact = ops.stationWidthLimit(conEntity) end)
    local slotMin, slotMax = nil, nil
    pcall(function() slotMin, slotMax = ops.stationLimits(component) end)
    local slotCount = type(component.slots) == "table" and #component.slots or 0
    local used = 0
    pcall(function() used = ops.stationUsedColumns(modules) end)

    local cells, info = layout.read(modules)
    local counts = { universal = 0, liquid = 0, bulk = 0, flatbed = 0, goods = 0 }
    local lines = {
        string.format(
            "Intelligent Cargo Station: inspection BEGIN; entity=%s; construction=%s; modules=%d; decoded=%d; width=%s; widthExact=%s; slotCount=%d; slotMin=%s; slotMax=%s; usedColumns=%s; widenMax=99",
            tostring(conEntity), tostring(component.fileName), info.total or 0, #cells,
            tostring(width), tostring(exact), slotCount, tostring(slotMin), tostring(slotMax), tostring(used)
        )
    }

    for id, entry in pairs(modules) do
        local decoded = layout.decode(id)
        local name = resourceName(entry)
        if decoded ~= nil and decoded.kind == "platform_cargo" then
            if string.find(name, "_liquid", 1, true) then
                counts.liquid = counts.liquid + 1
            elseif string.find(name, "_bulk", 1, true) then
                counts.bulk = counts.bulk + 1
            elseif string.find(name, "_flatbed", 1, true) then
                counts.flatbed = counts.flatbed + 1
            elseif string.find(name, "_goods", 1, true) then
                counts.goods = counts.goods + 1
            else
                counts.universal = counts.universal + 1
            end
        end
        if decoded ~= nil then
            lines[#lines + 1] = string.format(
                "Intelligent Cargo Station: module id=%s; kind=%s; i=%s; j=%s; resource=%s",
                tostring(id), tostring(decoded.kind), tostring(decoded.i), tostring(decoded.j), name
            )
        else
            lines[#lines + 1] = string.format(
                "Intelligent Cargo Station: module id=%s; kind=unresolved; resource=%s",
                tostring(id), name
            )
        end
    end

    -- Keep the BEGIN header first; sort only module rows for stable logs.
    -- Send the complete report as ONE logAlways entry: ASE throttles that channel
    -- to eight entries per second, so emitting every module separately truncates it.
    local header = lines[1]
    local body = {}
    for i = 2, #lines do body[#body + 1] = lines[i] end
    table.sort(body)
    local report = { header }
    for _, line in ipairs(body) do report[#report + 1] = line end
    report[#report + 1] = string.format(
        "Intelligent Cargo Station: cargo platform counts; universal=%d; liquid=%d; bulk=%d; flatbed=%d; goods=%d",
        counts.universal, counts.liquid, counts.bulk, counts.flatbed, counts.goods
    )
    report[#report + 1] = "Intelligent Cargo Station: inspection END; no station changes were made."

    local fullReport = table.concat(report, "\\n")
    if ops ~= nil and type(ops.logAlways) == "function" then
        local logOk = pcall(ops.logAlways,
            "icsb-inspect-report-" .. tostring(conEntity), fullReport)
        if not logOk then print(fullReport) end
    else
        print(fullReport)
    end
end

local recipe = constructionReactUtil.RegisterCustomSelectorBasedActionRecipe(
    "IntelligentCargoStationInspectAction",
    {
        isAvailable = function(_params) return true end,
        filter = function(entity) return resolve(entity) ~= nil end,
        onHover = function(_params, entity)
            if resolve(entity) == nil then return nil end
            -- The selector recipe expects the tooltip recipe nested under "param".
            -- ASE uses the same wrapper shape: return { param = tooltip(...) }.
            return {
                param = {
                    recipe = constructionReactUtil.SimpleTooltipRecipe,
                    param = { message = { message = "Inspect this built cargo station (no changes)." } },
                },
            }
        end,
        onSelect = function(_params, entity)
            local ok, err = pcall(inspect, entity)
            if not ok then
                emit("Intelligent Cargo Station: inspection callback error: " .. tostring(err))
            end
        end,
    }
)

local M = {}
M.getDefinition_inspect = function(constructionDefinition, _repository, _params)
    return {
        resName = constructionDefinition,
        icon = { icon = "advanced_station_editor::/gui/construction/tools/tool_copy_en.tga",
            lockedIcon = "advanced_station_editor::/gui/construction/tools/tool_copy_en.tga" },
        previewIcon = { icon = "advanced_station_editor::/gui/construction/tools/tool_preview.tga" },
        name = "Inspect cargo station",
        description = "Read the modules and width of an already-built modular station. Does not modify it.",
        action = "ACTION_CUSTOM",
        availability = { yearFrom = 0, yearTo = 0 },
        params = {},
        moduleType = "track",
        hudIcons = { componentTypes = { api.type.ComponentType.STATION_GROUP } },
        customAction = { recipe = recipe },
        menuCategory = { categories = { { category = "modules_editor", order = 6000 } } },
    }
end

function data()
    return M
end

return M
