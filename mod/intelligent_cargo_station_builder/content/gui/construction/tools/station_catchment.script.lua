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


local function entityName(entity)
    local name = ""
    pcall(function() name = api.engine.util.getEntityName(entity) or "" end)
    return tostring(name)
end

local function inspectPortCatchments(targetWarehouseIds)
    local rows = {}
    local ok, stations = pcall(api.engine.getEntitiesWithComponent, api.type.ComponentType.STATION)
    if not ok then
        return { "port scan FAILED; getEntitiesWithComponent(STATION): " .. tostring(stations) }
    end
    local waterCarrier = api.type.Carrier and api.type.Carrier.WATER or nil
    local shipMode = api.type.TransportMode and api.type.TransportMode.SHIP or nil
    local smallShipMode = api.type.TransportMode and api.type.TransportMode.SMALL_SHIP or nil
    local scanned, portCount, matchedCount = 0, 0, 0
    local groupFound, groupComponentFound, stationIndexed, carrierRead = 0, 0, 0, 0

    for _, station in ipairs(array(stations)) do
        scanned = scanned + 1
        local groupOk, group = pcall(api.engine.system.stationGroupSystem.getStationGroup, station)
        if groupOk and group ~= nil then
            groupFound = groupFound + 1
            local groupComponent = component(group, api.type.ComponentType.STATION_GROUP)
            local stationIndex = nil
            if groupComponent ~= nil then
                groupComponentFound = groupComponentFound + 1
                for index, member in ipairs(array(groupComponent.stations)) do
                    if tostring(member) == tostring(station) then
                        stationIndex = index - 1
                        break
                    end
                end
            end
            if stationIndex ~= nil then
                stationIndexed = stationIndexed + 1
                -- station=-1 requests the superset across all stations/terminals.
                -- TealDef specifies terminal=-1 only when station=-1.
                -- The stationIndex is retained for diagnostics, not this aggregate query.
                local carrierOk, carrierData = pcall(
                    api.engine.system.stationGroupSystem.getCarriers, group, -1, -1
                )
                if carrierOk then
                    carrierRead = carrierRead + 1
                    local carriers = array(type(carrierData) == "table" and carrierData[1] or nil)
                    local modes = array(type(carrierData) == "table" and carrierData[2] or nil)
                    local isWater = false
                    for _, carrier in ipairs(carriers) do
                        if waterCarrier ~= nil and carrier == waterCarrier then isWater = true end
                    end
                    for _, mode in ipairs(modes) do
                        if (shipMode ~= nil and mode == shipMode)
                            or (smallShipMode ~= nil and mode == smallShipMode) then
                            isWater = true
                        end
                    end
                    if isWater then
                        portCount = portCount + 1
                        local catchmentOk, portCatchables = pcall(
                            api.engine.system.catchmentAreaSystem.getStationCatchables, station, true
                        )
                        local warehouseRows, matches = {}, {}
                        if catchmentOk then
                            for _, catchable in ipairs(array(portCatchables)) do
                                local warehouse = component(catchable, api.type.ComponentType.WAREHOUSE)
                                if warehouse ~= nil then
                                    local id = tostring(catchable)
                                    local label = id .. ":" .. entityName(catchable)
                                    warehouseRows[#warehouseRows + 1] = label
                                    if targetWarehouseIds[id] then
                                        matches[#matches + 1] = label
                                        matchedCount = matchedCount + 1
                                    end
                                end
                            end
                        end
                        table.sort(warehouseRows)
                        table.sort(matches)
                        rows[#rows + 1] = string.format(
                            "port station=%s; name=%s; group=%s; stationIndex=%s; catchmentOk=%s; warehouses=[%s]; matchedTargetWarehouses=[%s]",
                            tostring(station), entityName(station), tostring(group),
                            tostring(stationIndex), tostring(catchmentOk),
                            table.concat(warehouseRows, ","), table.concat(matches, ",")
                        )
                    end
                else
                    rows[#rows + 1] = "station=" .. tostring(station) .. "; getCarriers FAILED=" .. tostring(carriers)
                end
            end
        end
    end
    table.sort(rows)
    table.insert(rows, 1, string.format(
        "port scan summary; stations=%d; groupsFound=%d; groupComponents=%d; stationIndexes=%d; carrierReads=%d; waterStations=%d; targetWarehouseMatches=%d",
        scanned, groupFound, groupComponentFound, stationIndexed, carrierRead, portCount, matchedCount
    ))
    return rows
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
    local townDemandByCargo = {}
    local targetWarehouseIds = {}
    for _, catchable in ipairs(array(catchables)) do
        local industry = component(catchable, api.type.ComponentType.INDUSTRY)
        local warehouse = nil
        local townBuilding = nil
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
                targetWarehouseIds[tostring(catchable)] = true
            else
                townBuilding = component(catchable, api.type.ComponentType.TOWN_BUILDING)
                if townBuilding ~= nil then
                    kind = "town-building"
                    stockList = townBuilding.stockList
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
                    local stockType = stockKind(stock.type)
                    local name, classes = cargoNameAndClasses(cargoId)
                    cargoRows[#cargoRows + 1] = string.format(
                        "%s:%s(id=%s;classes=%s)", stockType, name, tostring(cargoId), classes
                    )
                    -- A town building's InputStock is direct evidence that this
                    -- catchment building accepts the cargo. Do not infer demand
                    -- from the station-to-town association or town-wide totals.
                    if kind == "town-building" and stockType == "input" and cargoId ~= nil then
                        townDemandByCargo[cargoId] = townDemandByCargo[cargoId] or {
                            name = name, classes = classes, buildings = {}
                        }
                        townDemandByCargo[cargoId].buildings[#townDemandByCargo[cargoId].buildings + 1] =
                            tostring(catchable)
                    end
                end
            else
                cargoRows[#cargoRows + 1] = "stock-list-unavailable"
            end

            local name = ""
            pcall(function() name = api.engine.util.getEntityName(catchable) or "" end)

            -- A warehouse's construction link is the reliable place to distinguish
            -- port warehouses from ordinary city warehouses. Record the linked
            -- construction identity and its top-level params for comparison.
            local warehouseLink = ""
            if kind == "warehouse" then
                local linkedConstruction = warehouse and warehouse.construction or nil
                local linkedComponent = component(linkedConstruction, api.type.ComponentType.CONSTRUCTION)
                if linkedComponent == nil then
                    warehouseLink = string.format(
                        "warehouseConstruction=%s; linkedConstructionComponent=unavailable",
                        tostring(linkedConstruction)
                    )
                else
                    local paramParts = {}
                    if type(linkedComponent.params) == "table" then
                        local moduleParts = {}
                        local linkedModules = linkedComponent.params.modules
                        if type(linkedModules) == "table" then
                            local moduleKeys = {}
                            for moduleKey in pairs(linkedModules) do moduleKeys[#moduleKeys + 1] = moduleKey end
                            table.sort(moduleKeys, function(a, b)
                                local na, nb = tonumber(a), tonumber(b)
                                if na ~= nil and nb ~= nil then return na < nb end
                                return tostring(a) < tostring(b)
                            end)
                            for _, moduleKey in ipairs(moduleKeys) do
                                local entry = linkedModules[moduleKey]
                                local resourceName = ""
                                local variant = ""
                                if type(entry) == "table" then
                                    resourceName = tostring(entry.name or entry.fileName or entry.res or "")
                                    variant = tostring(entry.variant)
                                else
                                    resourceName = tostring(entry)
                                end
                                moduleParts[#moduleParts + 1] = tostring(moduleKey) .. "=" .. resourceName .. ";variant=" .. variant
                            end
                        end
                        paramParts[#paramParts + 1] = "moduleEntries=[" .. table.concat(moduleParts, "|") .. "]"
                        local keys = {}
                        for key in pairs(linkedComponent.params) do keys[#keys + 1] = tostring(key) end
                        table.sort(keys)
                        for _, key in ipairs(keys) do
                            local value = linkedComponent.params[key]
                            local valueType = type(value)
                            if value == nil or valueType == "string" or valueType == "number" or valueType == "boolean" then
                                paramParts[#paramParts + 1] = key .. "=" .. tostring(value)
                            elseif valueType == "table" then
                                local childKeys = {}
                                for childKey in pairs(value) do childKeys[#childKeys + 1] = tostring(childKey) end
                                table.sort(childKeys)
                                paramParts[#paramParts + 1] = key .. "={keys:" .. table.concat(childKeys, ",") .. "}"
                            else
                                paramParts[#paramParts + 1] = key .. "=<" .. valueType .. ">"
                            end
                        end
                    else
                        paramParts[#paramParts + 1] = "params=<" .. type(linkedComponent.params) .. ">"
                    end
                    warehouseLink = string.format(
                        "warehouseConstruction=%s; constructionFile=%s; constructionParams=[%s]",
                        tostring(linkedConstruction), tostring(linkedComponent.fileName),
                        table.concat(paramParts, ",")
                    )
                end
            end
            rows[#rows + 1] = string.format(
                "entity=%s; kind=%s; name=%s; stockList=%s; %s; cargos=[%s]",
                tostring(catchable), kind, tostring(name), tostring(stockList),
                warehouseLink, table.concat(cargoRows, ",")
            )
        end
    end

    local portRows = inspectPortCatchments(targetWarehouseIds)

    local demandRows = {}
    for cargoId, demand in pairs(townDemandByCargo) do
        table.sort(demand.buildings)
        demandRows[#demandRows + 1] = string.format(
            "%s(id=%s;classes=%s;catchmentBuildings=%d;buildingEntities=[%s])",
            demand.name, tostring(cargoId), demand.classes, #demand.buildings,
            table.concat(demand.buildings, ",")
        )
    end
    table.sort(rows)
    table.sort(demandRows)
    local report = {
        string.format(
            "Intelligent Cargo Station: catchment BEGIN; station=%s; construction=%s; catchables=%d; industries=%d; warehouses=%d; townBuildings=%d; ignored=%d; townDemandCargoTypes=%d",
            tostring(entity), tostring(con), #array(catchables), industryCount, warehouseCount,
            townBuildingCount, ignored, #demandRows
        )
    }
    for _, row in ipairs(rows) do
        report[#report + 1] = "Intelligent Cargo Station: catchment item; " .. row
    end
    for _, row in ipairs(portRows) do
        report[#report + 1] = "Intelligent Cargo Station: " .. row
    end
    for _, row in ipairs(demandRows) do
        report[#report + 1] = "Intelligent Cargo Station: town catchment demand; " .. row
    end
    report[#report + 1] = "Intelligent Cargo Station: catchment END; read-only; demand is based only on TOWN_BUILDING InputStock entries; no station changes were made."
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
                    param = { message = { message = "List catchment cargo receivers and identify port warehouses by matching water-station catchments (read-only)." } },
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
        description = "List catchment cargo receivers and match warehouses against water-station catchments. Read-only.",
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
