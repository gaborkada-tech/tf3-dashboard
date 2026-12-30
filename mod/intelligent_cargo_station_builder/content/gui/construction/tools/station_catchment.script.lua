-- Read-only catchment diagnostic. Reuses the dashboard export's getStationCatchables API.
local constructionReactUtil = ug_require "::/gui/construction/construction_react_util.tl"

local ops
local function loadModule(path)
    local ok, value = pcall(function() return ug_require(path) end)
    if ok and type(value) == "table" then return value end
    ok, value = pcall(function() return require(path) end)
    if ok and type(value) == "table" then return value end
    return nil
end
ops = loadModule("advanced_station_editor::/bg_editor/bg_ops.lua")

local function emit(message)
    if ops ~= nil and type(ops.logAlways) == "function" then
        local ok = pcall(ops.logAlways, "icsb-catchment-" .. tostring(message), message)
        if ok then return end
    end
    print(message)
end

local function resolve(entity)
    if ops == nil then return nil end
    local ok, con = pcall(ops.toConstructionEntity, entity)
    if not ok or con == nil then return nil end
    local validOk, valid = pcall(ops.isEditableStation, con)
    if not validOk or not valid then return nil end
    return con
end

local function array(value)
    local out = {}
    if value == nil then return out end
    pcall(function()
        for i = 1, #value do out[#out + 1] = value[i] end
    end)
    if #out == 0 then
        pcall(function() for _, v in pairs(value) do out[#out + 1] = v end end)
    end
    return out
end

local function component(entity, componentType)
    if entity == nil then return nil end
    local ok, value = pcall(api.engine.getComponent, entity, componentType)
    if ok then return value end
    return nil
end

local function cargoNameAndClasses(cargoId)
    if cargoId == nil then return "unknown", "unknown" end
    local name = tostring(cargoId)
    local classes = {}
    pcall(function()
        local cargo = api.res.cargoTypeRep.get(cargoId)
        if cargo and cargo.name and cargo.name ~= "" then name = tostring(cargo.name) end
        if cargo then
            for _, className in ipairs(array(cargo.cargoClasses)) do
                classes[#classes + 1] = tostring(className)
            end
        end
    end)
    table.sort(classes)
    return name, (#classes > 0 and table.concat(classes, "+") or "none")
end

local function stockKind(value)
    local enum = api.type.enum.StockListType
    for _, key in ipairs({ "InputStock", "OutputStock", "StorageStock" }) do
        local ok, enumValue = pcall(function() return enum[key] end)
        if ok and enumValue == value then
            if key == "InputStock" then return "input" end
            if key == "OutputStock" then return "output" end
            return "storage"
        end
    end
    return "unknown(" .. tostring(value) .. ")"
end

local function inspect(entity)
    if ops == nil then
        emit("Intelligent Cargo Station: catchment inspection unavailable; Advanced Station Editor could not be loaded.")
        return
    end
    local con = resolve(entity)
    if con == nil then
        emit("Intelligent Cargo Station: selected entity is not an editable modular station.")
        return
    end

    local ok, catchables = pcall(
        api.engine.system.catchmentAreaSystem.getStationCatchables, entity, true
    )
    if not ok then
        emit("Intelligent Cargo Station: getStationCatchables FAILED; station=" .. tostring(entity)
            .. "; error=" .. tostring(catchables))
        return
    end

    local rows, industryCount, warehouseCount, townBuildingCount, ignored = {}, 0, 0, 0, 0
    for _, catchable in ipairs(array(catchables)) do
        local industry = component(catchable, api.type.ComponentType.INDUSTRY)
        local warehouse = nil
        local kind, stockList
        if industry ~= nil then
            kind = "industry"
            stockList = industry.stockList
            industryCount = industryCount + 1
        else
            warehouse = component(catchable, api.type.ComponentType.WAREHOUSE)
            if warehouse ~= nil then
                kind = "warehouse"
                stockList = warehouse.stockList
                warehouseCount = warehouseCount + 1
            else
                local townBuilding = component(catchable, api.type.ComponentType.TOWN_BUILDING)
                if townBuilding ~= nil then
                    townBuildingCount = townBuildingCount + 1
                else
                    ignored = ignored + 1
                end
            end
        end

        if kind ~= nil then
            local stockComponent = component(stockList, api.type.ComponentType.STOCK_LIST)
            local cargoRows = {}
            if stockComponent ~= nil then
                for _, stock in ipairs(array(stockComponent.stocks)) do
                    local cargoId = stock.cargoType
                    local name, classes = cargoNameAndClasses(cargoId)
                    cargoRows[#cargoRows + 1] = string.format(
                        "%s:%s(id=%s;classes=%s)", stockKind(stock.type), name, tostring(cargoId), classes
                    )
                end
            else
                cargoRows[#cargoRows + 1] = "stock-list-unavailable"
            end

            local name = ""
            pcall(function() name = api.engine.util.getEntityName(catchable) or "" end)
            rows[#rows + 1] = string.format(
                "entity=%s; kind=%s; name=%s; stockList=%s; cargos=[%s]",
                tostring(catchable), kind, tostring(name), tostring(stockList), table.concat(cargoRows, ",")
            )
        end
    end

    -- The station-to-town map is also used by the dashboard export.
    -- The API returns the town window's supplied / needed values per cargo type.
    local townId, townName, townSupplyRows = nil, "", {}
    pcall(function()
        local stationToTown = api.engine.system.stationSystem.getStation2TownMap()
        townId = stationToTown and stationToTown[entity] or nil
    end)
    if townId ~= nil then
        pcall(function() townName = api.engine.util.getEntityName(townId) or "" end)
        local okSupply, supply = pcall(
            api.engine.system.townBuildingSystem.getCargoSupplyAndLimit, townId
        )
        if okSupply and supply ~= nil then
            for cargoId, values in pairs(supply) do
                local pair = array(values)
                local name, classes = cargoNameAndClasses(cargoId)
                townSupplyRows[#townSupplyRows + 1] = string.format(
                    "%s(id=%s;classes=%s;supply=%s;needed=%s)",
                    name, tostring(cargoId), classes, tostring(pair[1]), tostring(pair[2])
                )
            end
            table.sort(townSupplyRows)
        else
            townSupplyRows[#townSupplyRows + 1] = "town-cargo-supply-unavailable:" .. tostring(supply)
        end
    else
        townSupplyRows[#townSupplyRows + 1] = "station-town-mapping-unavailable"
    end

    table.sort(rows)
    local report = {
        string.format(
            "Intelligent Cargo Station: catchment BEGIN; station=%s; construction=%s; catchables=%d; industries=%d; warehouses=%d; townBuildings=%d; ignored=%d; town=%s(%s)",
            tostring(entity), tostring(con), #array(catchables), industryCount, warehouseCount,
            townBuildingCount, ignored, tostring(townId), tostring(townName)
        )
    }
    for _, row in ipairs(rows) do
        report[#report + 1] = "Intelligent Cargo Station: catchment item; " .. row
    end
    for _, row in ipairs(townSupplyRows) do
        report[#report + 1] = "Intelligent Cargo Station: town cargo demand; " .. row
    end
    report[#report + 1] = "Intelligent Cargo Station: catchment END; read-only; no station changes were made."
    local fullReport = table.concat(report, "\\n")
    if ops ~= nil and type(ops.logAlways) == "function" then
        local logOk = pcall(ops.logAlways, "icsb-catchment-report-" .. tostring(entity), fullReport)
        if not logOk then print(fullReport) end
    else
        print(fullReport)
    end
end

local recipe = constructionReactUtil.RegisterCustomSelectorBasedActionRecipe(
    "IntelligentCargoStationCatchmentInspectAction",
    {
        isAvailable = function(_params) return true end,
        filter = function(entity) return resolve(entity) ~= nil end,
        onHover = function(_params, entity)
            if resolve(entity) == nil then return nil end
            return {
                param = {
                    recipe = constructionReactUtil.SimpleTooltipRecipe,
                    param = { message = { message = "List catchment industries, warehouses, town buildings and town cargo supply/needs (read-only)." } },
                },
            }
        end,
        onSelect = function(_params, entity)
            local ok, err = pcall(inspect, entity)
            if not ok then
                emit("Intelligent Cargo Station: catchment inspection callback error: " .. tostring(err))
            end
        end,
    }
)

local M = {}
M.getDefinition_catchment = function(constructionDefinition, _repository, _params)
    local icon = "advanced_station_editor::/gui/construction/tools/tool_copy_en.tga"
    return {
        resName = constructionDefinition,
        icon = { icon = icon, lockedIcon = icon },
        previewIcon = { icon = "advanced_station_editor::/gui/construction/tools/tool_preview.tga" },
        name = "Inspect station catchment",
        description = "List catchment industries, warehouses and town cargo supply/needs. Read-only.",
        action = "ACTION_CUSTOM",
        availability = { yearFrom = 0, yearTo = 0 },
        params = {},
        moduleType = "track",
        hudIcons = { componentTypes = { api.type.ComponentType.STATION_GROUP } },
        customAction = { recipe = recipe },
        menuCategory = { categories = { { category = "modules_editor", order = 6030 } } },
    }
end

function data()
    return M
end
return M
