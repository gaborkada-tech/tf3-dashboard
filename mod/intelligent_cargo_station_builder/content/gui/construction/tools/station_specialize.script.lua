-- Convert universal cargo platforms on an already-built station to match catchment demand.
-- Existing specialized platforms are never changed; surplus universal platforms stay universal.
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

local CARGO_BASE = 6400000
local CLASS_ORDER = { "liquid", "bulk", "flatbed", "goods" }
local CLASS_SUFFIX = { liquid = "_liquid", bulk = "_bulk", flatbed = "_flatbed", goods = "_goods" }
local function normalizeCargoResource(name)
    local base = name
    local changed = true
    while changed do
        changed = false
        for _, className in ipairs(CLASS_ORDER) do
            local normalized, count = string.gsub(base, CLASS_SUFFIX[className] .. "%.module$", ".module")
            if count > 0 then
                base = normalized
                changed = true
                break
            end
        end
    end
    return base
end
local function isUniversalCargoResource(name)
    return type(name) == "string" and name == normalizeCargoResource(name)
end
local PLATFORM_SEGMENTS = { -3, -2, -1, 0, 1, 2, 3, 4 }
local TARGET_WIDTH = 99

local function emit(message)
    if ops ~= nil and type(ops.logAlways) == "function" then
        local ok = pcall(ops.logAlways, "icsb-convert-demand-" .. tostring(message), message)
        if ok then return end
    end
    print(message)
end

-- Critical diagnostics bypass ASE's per-second log budget. Keep this for
-- the short rebuild/metadata hand-off only, not for planning or hover paths.
local function emitCritical(message)
    print("[ICSB] " .. tostring(message))
end

local function array(value)
    local out = {}
    if value == nil then return out end
    pcall(function() for i = 1, #value do out[#out + 1] = value[i] end end)
    if #out == 0 then pcall(function() for _, v in pairs(value) do out[#out + 1] = v end end) end
    return out
end

local function component(entity, componentType)
    local ok, value = pcall(api.engine.getComponent, entity, componentType)
    if ok then return value end
    return nil
end

local function resolve(entity)
    if ops == nil then return nil end
    local ok, con = pcall(ops.toConstructionEntity, entity)
    if not ok or con == nil then return nil end
    local validOk, valid = pcall(ops.isEditableStation, con)
    if not validOk or not valid then return nil end
    return con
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
    return "unknown"
end

local function cargoInfo(cargoId)
    local name, selected = tostring(cargoId), nil
    local ok, cargo = pcall(api.res.cargoTypeRep.get, cargoId)
    if ok and cargo ~= nil then
        if cargo.name ~= nil and cargo.name ~= "" then name = tostring(cargo.name) end
        local classes = {}
        for _, value in ipairs(array(cargo.cargoClasses)) do
            local s = string.lower(tostring(value))
            for _, className in ipairs(CLASS_ORDER) do
                if string.find(s, className, 1, true) then classes[className] = true end
            end
        end
        -- Universal is deliberately ignored: only an explicit cargo class chooses a platform.
        for _, className in ipairs(CLASS_ORDER) do
            if classes[className] then selected = className; break end
        end
    end
    return name, selected
end

local function countModules(modules)
    local n = 0
    for _ in pairs(modules or {}) do n = n + 1 end
    return n
end

local function signature(modules)
    local keys, values = {}, {}
    for id, entry in pairs(modules or {}) do
        keys[#keys + 1] = tostring(id)
        local name = layout.entryName(entry)
        local variant = type(entry) == "table" and tostring(entry.variant) or "nil"
        values[tostring(id)] = tostring(name) .. "|" .. variant
    end
    table.sort(keys)
    local out = {}
    for _, id in ipairs(keys) do out[#out + 1] = id .. "=" .. values[id] end
    return table.concat(out, ";")
end

-- The modular station updateFn expects every params.modules entry to expose
-- resource metadata (k.metadata.track/platform/cargo_platform). Rebuilding
-- entries through ASE's layout helpers can copy name/variant but lose metadata
-- when the source entry exposes it through a proxy/metatable. Re-resolve it
-- from the final module resource name before creating the construction proposal.
local function attachModuleMetadata(modules)
    local count, missing = 0, {}
    for id, entry in pairs(modules or {}) do
        local nameOk, name = pcall(layout.entryName, entry)
        if not nameOk or type(name) ~= "string" or name == "" then
            missing[#missing + 1] = tostring(id) .. ":missing_name:" .. tostring(name)
        else
            local lookupOk, metadata, lookupError = pcall(function()
                local moduleRep = api.res and api.res.moduleRep
                if moduleRep == nil then error("api.res.moduleRep_unavailable") end
                local moduleId = moduleRep.find(name)
                if type(moduleId) ~= "number" or moduleId < 0 then
                    error("moduleRep.find_failed:" .. tostring(moduleId) .. ":resource=" .. name)
                end
                local desc = moduleRep.get(moduleId)
                if desc == nil then error("moduleRep.get_returned_nil") end
                if type(desc.metadata) ~= "table" then
                    error("descriptor_metadata_not_table:" .. tostring(desc.metadata))
                end
                return desc.metadata
            end)
            if not lookupOk or type(metadata) ~= "table" then
                missing[#missing + 1] = tostring(id) .. ":" .. name .. ":" .. tostring(metadata or lookupError)
            else
                if type(entry) ~= "table" then
                    entry = { name = name, variant = 0 }
                    modules[id] = entry
                end
                entry.metadata = metadata
                count = count + 1
            end
        end
    end
    return #missing == 0, count, missing
end

local function lineFreightCargoIds(lineEntity)
    local ok, usages = pcall(api.engine.util.line.getLineCapacityUsages, lineEntity, false)
    if not ok or type(usages) ~= "table" then return {} end
    -- Match the dashboard export's dense-array / cargo-id-map detection.
    local n, dense = 0, usages[0] == nil
    for key in pairs(usages) do
        n = n + 1
        if type(key) ~= "number" or key < 1 or key % 1 ~= 0 then dense = false end
    end
    dense = dense and n > 0 and usages[n] ~= nil
    local cargoIds = {}
    for key, usage in pairs(usages) do
        local cargoId = dense and (tonumber(key) - 1) or tonumber(key)
        local used = tonumber(usage.used) or 0
        local capacity = tonumber(usage.capacity) or 0
        if cargoId ~= nil and (used > 0 or capacity > 0) then
            local _, className = cargoInfo(cargoId)
            if className ~= nil then cargoIds[tostring(cargoId)] = cargoId end
        end
    end
    return cargoIds
end

local function collectPortDemand(targetWarehouseIds)
    local cargoIds, stats = {}, {
        lines = 0, waterLines = 0, freightWaterLines = 0, matchedLines = 0,
        matchedWarehouses = {}, sourceOutputStocks = 0,
    }
    local hasTargetWarehouse = next(targetWarehouseIds) ~= nil
    if not hasTargetWarehouse then return cargoIds, stats end

    local playerOk, player = pcall(api.engine.util.getPlayer)
    if not playerOk or player == nil then
        return nil, nil, "getPlayer failed: " .. tostring(player)
    end
    local linesOk, lines = pcall(api.engine.system.lineSystem.getLinesForPlayer, player)
    if not linesOk or lines == nil then
        return nil, nil, "lineSystem.getLinesForPlayer failed: " .. tostring(lines)
    end

    local transportModes = api.type.enum.TransportMode
    local shipMode = transportModes and transportModes.SHIP or nil
    local smallShipMode = transportModes and transportModes.SMALL_SHIP or nil
    if shipMode == nil and smallShipMode == nil then
        return nil, nil, "TransportMode.SHIP/SMALL_SHIP enum values unavailable"
    end

    local seenCargo, seenWarehouse = {}, {}
    for _, lineEntity in ipairs(array(lines)) do
        stats.lines = stats.lines + 1
        local line = component(lineEntity, api.type.ComponentType.LINE)
        if line ~= nil then
            local modesOk, modes = pcall(
                api.engine.util.line.getLineTransportModesUnion, lineEntity
            )
            local isWaterLine = false
            if modesOk and type(modes) == "table" then
                for mode, enabled in pairs(modes) do
                    if enabled and (mode == shipMode or mode == smallShipMode) then
                        isWaterLine = true
                        break
                    end
                end
            end

            if isWaterLine then
                stats.waterLines = stats.waterLines + 1
                -- Passenger-only ship routes identify ports too, but must not create
                -- cargo-platform demand. Require freight capacity and match its cargo IDs.
                local lineCargoIds = lineFreightCargoIds(lineEntity)
                if next(lineCargoIds) ~= nil then
                    stats.freightWaterLines = stats.freightWaterLines + 1
                    local stops = {}
                    for _, stop in ipairs(array(line.stops)) do
                        local groupId = stop.stationGroup
                        local stationIndex = tonumber(stop.station)
                        if groupId ~= nil and stationIndex ~= nil and stationIndex >= 0 then
                            local group = component(groupId, api.type.ComponentType.STATION_GROUP)
                            local groupStations = array(group and group.stations)
                            local stationEntity = groupStations[stationIndex + 1]
                            if stationEntity ~= nil then
                                local catchmentOk, catchables = pcall(
                                    api.engine.system.catchmentAreaSystem.getStationCatchables,
                                    stationEntity, true
                                )
                                stops[#stops + 1] = {
                                    entity = stationEntity,
                                    catchables = catchmentOk and array(catchables) or {},
                                    catchmentOk = catchmentOk,
                                }
                            end
                        end
                    end

                    local lineMatchesTarget = false
                    for _, stopData in ipairs(stops) do
                        for _, catchable in ipairs(stopData.catchables) do
                            if targetWarehouseIds[tostring(catchable)] then
                                lineMatchesTarget = true
                                seenWarehouse[tostring(catchable)] = true
                            end
                        end
                    end

                    if lineMatchesTarget then
                        stats.matchedLines = stats.matchedLines + 1
                        -- Aggregate all producers/routes into the matched warehouse(s)
                        -- once per cargo type, not once per producer or line.
                        for _, stopData in ipairs(stops) do
                            if stopData.catchmentOk then
                                for _, catchable in ipairs(stopData.catchables) do
                                    local industry = component(catchable, api.type.ComponentType.INDUSTRY)
                                    if industry ~= nil then
                                        local stockList = component(industry.stockList, api.type.ComponentType.STOCK_LIST)
                                        if stockList ~= nil then
                                            for _, stock in ipairs(array(stockList.stocks)) do
                                                local cargoId = tonumber(stock.cargoType) or stock.cargoType
                                                if stockKind(stock.type) == "output"
                                                    and cargoId ~= nil and cargoId >= 0
                                                    and lineCargoIds[tostring(cargoId)] ~= nil then
                                                    stats.sourceOutputStocks = stats.sourceOutputStocks + 1
                                                    seenCargo[tostring(cargoId)] = cargoId
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    for id in pairs(seenWarehouse) do stats.matchedWarehouses[#stats.matchedWarehouses + 1] = id end
    table.sort(stats.matchedWarehouses)
    for key, cargoId in pairs(seenCargo) do cargoIds[key] = cargoId end
    return cargoIds, stats
end

local function buildDemand(catchables)
    local counts = { liquid = 0, bulk = 0, flatbed = 0, goods = 0 }
    local townSeen, industrySeen = {}, {}
    local unknown = {}
    local targetWarehouseIds = {}
    for _, entity in ipairs(array(catchables)) do
        local industry = component(entity, api.type.ComponentType.INDUSTRY)
        local town = component(entity, api.type.ComponentType.TOWN_BUILDING)
        local warehouse = component(entity, api.type.ComponentType.WAREHOUSE)
        local kind, stockList
        if industry ~= nil then kind, stockList = "industry", industry.stockList
        elseif town ~= nil then kind, stockList = "town", town.stockList
        elseif warehouse ~= nil then
            targetWarehouseIds[tostring(entity)] = true
        end
        if kind ~= nil then
            local sl = component(stockList, api.type.ComponentType.STOCK_LIST)
            if sl ~= nil then
                for _, stock in ipairs(array(sl.stocks)) do
                    local sk = stockKind(stock.type)
                    local cargoId = tonumber(stock.cargoType) or stock.cargoType
                    if cargoId ~= nil and cargoId >= 0 and
                        ((kind == "town" and sk == "input") or
                         (kind == "industry" and (sk == "input" or sk == "output"))) then
                        local key = tostring(cargoId)
                        if kind == "town" then
                            if not townSeen[key] then
                                townSeen[key] = true
                                local name, className = cargoInfo(cargoId)
                                if className then counts[className] = counts[className] + 1
                                else unknown[#unknown + 1] = "town:" .. name end
                            end
                        else
                            local uniqueKey = tostring(entity) .. "|" .. sk .. "|" .. key
                            if not industrySeen[uniqueKey] then
                                industrySeen[uniqueKey] = true
                                local name, className = cargoInfo(cargoId)
                                if className then counts[className] = counts[className] + 1
                                else unknown[#unknown + 1] = "industry:" .. tostring(entity) .. ":" .. name end
                            end
                        end
                    end
                end
            end
        end
    end

    local portCargoIds, portStats, portError = collectPortDemand(targetWarehouseIds)
    if portError ~= nil then return nil, nil, nil, portError end
    local portCargoRows = {}
    for _, cargoId in pairs(portCargoIds) do
        local name, className = cargoInfo(cargoId)
        if className then
            counts[className] = counts[className] + 1
            portCargoRows[#portCargoRows + 1] = name .. "(id=" .. tostring(cargoId) .. ";class=" .. className .. ")"
        else
            unknown[#unknown + 1] = "port:" .. name
        end
    end
    table.sort(portCargoRows)
    portStats.cargoRows = portCargoRows
    return counts, unknown, portStats
end

local function convert(entity, afterWiden)
    if ops == nil or layout == nil then
        emit("Intelligent Cargo Station: specialization unavailable; ASE modules could not be loaded.")
        return
    end
    local conEntity = resolve(entity)
    if conEntity == nil then emit("Intelligent Cargo Station: specialization aborted; not an editable station."); return end
    local con = component(conEntity, api.type.ComponentType.CONSTRUCTION)
    if con == nil or type(con.params) ~= "table" or type(con.params.modules) ~= "table" then
        emit("Intelligent Cargo Station: specialization aborted; station modules unavailable."); return
    end

    local ok, catchables = pcall(api.engine.system.catchmentAreaSystem.getStationCatchables, entity, true)
    if not ok or catchables == nil then
        emit("Intelligent Cargo Station: specialization aborted; catchment query failed: " .. tostring(catchables)); return
    end
    local demand, unknown, portStats, demandError = buildDemand(catchables)
    if demandError ~= nil then
        emit("Intelligent Cargo Station: specialization aborted; port demand scan failed: " .. tostring(demandError))
        return
    end
    local ordered = {}
    for _, className in ipairs(CLASS_ORDER) do
        local n = demand[className]
        if n > 0 then ordered[#ordered + 1] = { name = className, count = n } end
    end
    table.sort(ordered, function(a, b)
        local oddA, oddB = a.count % 2 == 1, b.count % 2 == 1
        if oddA ~= oddB then return oddA end
        if a.count ~= b.count then return a.count < b.count end
        local rank = { liquid = 1, bulk = 2, flatbed = 3, goods = 4 }
        return rank[a.name] < rank[b.name]
    end)

    local modules = con.params.modules
    local platforms = {}
    for id, entry in pairs(modules) do
        local decoded = layout.decode(id)
        if decoded ~= nil and decoded.kind == "platform_cargo" then
            local i, j = tonumber(decoded.i), tonumber(decoded.j)
            if i ~= nil and j ~= nil then
                platforms[i] = platforms[i] or { i = i, slots = {}, resource = nil, universal = false, valid = true }
                platforms[i].slots[j] = entry
                local resource = layout.entryName(entry)
                if platforms[i].resource == nil then platforms[i].resource = resource
                elseif platforms[i].resource ~= resource then platforms[i].valid = false end
            end
        end
    end

    local universal = {}
    local existingSpecialized = { liquid = 0, bulk = 0, flatbed = 0, goods = 0 }
    for _, platform in pairs(platforms) do
        local complete = true
        for _, j in ipairs(PLATFORM_SEGMENTS) do if platform.slots[j] == nil then complete = false end end
        local name = tostring(platform.resource or "")
        platform.universal = platform.valid and complete and string.match(name, "platform_cargo_era_[^/]+%.module$") ~= nil and isUniversalCargoResource(name)
        if platform.universal then
            universal[#universal + 1] = platform
        elseif platform.valid and complete then
            for _, className in ipairs(CLASS_ORDER) do
                if string.match(name, CLASS_SUFFIX[className] .. "%.module$") then
                    existingSpecialized[className] = existingSpecialized[className] + 1
                    platform.className = className
                    break
                end
            end
        end
    end
    table.sort(universal, function(a, b) return a.i < b.i end)

    -- Existing specialized platforms already satisfy demand; only the remainder
    -- is assigned to universal platforms and then considered for expansion.
    local remainingRows, remainingBeforeUniversal = {}, {}
    for _, className in ipairs(CLASS_ORDER) do
        local remaining = math.max(0, demand[className] - existingSpecialized[className])
        remainingBeforeUniversal[className] = remaining
        if remaining > 0 then remainingRows[#remainingRows + 1] = { name = className, count = remaining } end
    end
    table.sort(remainingRows, function(a, b)
        local oddA, oddB = a.count % 2 == 1, b.count % 2 == 1
        if oddA ~= oddB then return oddA end
        if a.count ~= b.count then return a.count < b.count end
        local rank = { liquid = 1, bulk = 2, flatbed = 3, goods = 4 }
        return rank[a.name] < rank[b.name]
    end)

    local newModules = {}
    for id, entry in pairs(modules) do newModules[id] = entry end
    local conversions, planRows = 0, {}
    local universalAssigned = { liquid = 0, bulk = 0, flatbed = 0, goods = 0 }
    local remainingTotal = 0
    for _, row in ipairs(remainingRows) do remainingTotal = remainingTotal + row.count end
    local assignments = math.min(#universal, remainingTotal)
    local demandIndex, demandUsed = 1, 0
    for p = 1, assignments do
        local platform = universal[p]
        local demandRow = remainingRows[demandIndex]
        if demandRow == nil then break end
        local targetResource = string.gsub(platform.resource, "%.module$", CLASS_SUFFIX[demandRow.name] .. ".module")
        for _, j in ipairs(PLATFORM_SEGMENTS) do
            local id = CARGO_BASE + 1000 * platform.i + 10 * j
            local oldEntry = modules[id]
            local newEntry = {}
            for key, value in pairs(oldEntry) do newEntry[key] = value end
            newEntry.name = targetResource
            if newEntry.variant == nil then
                emit("Intelligent Cargo Station: specialization aborted; missing variant at slot=" .. tostring(id)); return
            end
            newModules[id] = newEntry
        end
        conversions = conversions + 1
        universalAssigned[demandRow.name] = universalAssigned[demandRow.name] + 1
        planRows[#planRows + 1] = tostring(platform.i) .. "=>" .. demandRow.name
        demandUsed = demandUsed + 1
        if demandUsed >= demandRow.count then demandIndex = demandIndex + 1; demandUsed = 0 end
    end

    local demandTotal = demand.liquid + demand.bulk + demand.flatbed + demand.goods
    local demandText = string.format("liquid=%d;bulk=%d;flatbed=%d;goods=%d", demand.liquid, demand.bulk, demand.flatbed, demand.goods)
    emit("Intelligent Cargo Station: port demand; lines=" .. tostring(portStats.lines) ..
        "; waterLines=" .. tostring(portStats.waterLines) ..
        "; freightWaterLines=" .. tostring(portStats.freightWaterLines) ..
        "; matchedLines=" .. tostring(portStats.matchedLines) ..
        "; matchedWarehouses=[" .. table.concat(portStats.matchedWarehouses, ",") .. "]" ..
        "; uniqueCargoTypes=" .. tostring(#portStats.cargoRows) ..
        "; cargos=[" .. table.concat(portStats.cargoRows, ",") .. "]" ..
        "; sourceOutputStockEntries=" .. tostring(portStats.sourceOutputStocks))
    emit("Intelligent Cargo Station: specialization PLAN; demand={" .. demandText .. "}; universalPlatforms=" ..
        tostring(#universal) .. "; requiredPlatforms=" .. tostring(demandTotal) .. "; conversions=" ..
        tostring(conversions) .. "; assignments=[" .. table.concat(planRows, ",") .. "]; surplusUniversalRemainUnchanged=true")
    if #unknown > 0 then emit("Intelligent Cargo Station: specialization ignored cargo without explicit platform class; " .. table.concat(unknown, ",")) end
    -- Resolve the target station width before planning any additional platforms.
    -- Current CONSTRUCTION.slots only describe the materialized grid, not the
    -- capacity of the ASE widened construction.
    local widthReadOk, currentWidth, widthExact = pcall(ops.stationWidthLimit, conEntity)
    if not widthReadOk then
        emit("Intelligent Cargo Station: width planning unavailable; reason=" .. tostring(currentWidth))
        return
    end
    if afterWiden == true and (currentWidth ~= TARGET_WIDTH or widthExact ~= true) then
        emit("Intelligent Cargo Station: specialization aborted; width verification failed after widening; width=" ..
            tostring(currentWidth) .. "; exact=" .. tostring(widthExact))
        return
    end

    -- Apply the width change as a separate first rebuild. Only after the engine
    -- has replaced the construction do we resolve it again and plan platform work
    -- against the new construction's actual slots.
    if currentWidth ~= TARGET_WIDTH or widthExact ~= true then
        local widenOk, widenPlan = pcall(ops.planWiden, conEntity, TARGET_WIDTH, { rawEntity = entity })
        if not widenOk or type(widenPlan) ~= "table" or widenPlan.ok ~= true then
            local reason = widenOk and type(widenPlan) == "table" and widenPlan.reason or tostring(widenPlan)
            emit("Intelligent Cargo Station: widening FAILED during planning; currentWidth=" ..
                tostring(currentWidth) .. "; widthExact=" .. tostring(widthExact) .. "; reason=" .. tostring(reason))
            return
        end
        emit("Intelligent Cargo Station: widening APPLY BEGIN; currentWidth=" .. tostring(currentWidth) ..
            "; targetWidth=" .. tostring(TARGET_WIDTH) ..
            "; targetConstruction=" .. tostring(widenPlan.report and widenPlan.report.res))
        local applyOk, applyResult = pcall(ops.apply, widenPlan, function(success, rolledBack)
            if success ~= true or rolledBack == true then
                emit("Intelligent Cargo Station: widening APPLY FAILED; commandSuccess=" ..
                    tostring(success) .. "; rolledBack=" .. tostring(rolledBack))
                return
            end
            local refreshedEntity = resolve(entity) or conEntity
            local verifiedWidth, verifiedExact = ops.stationWidthLimit(refreshedEntity)
            if verifiedWidth ~= TARGET_WIDTH or verifiedExact ~= true then
                emit("Intelligent Cargo Station: widening VERIFY FAILED; width=" ..
                    tostring(verifiedWidth) .. "; exact=" .. tostring(verifiedExact))
                return
            end
            emit("Intelligent Cargo Station: widening RESULT VERIFIED; width=" ..
                tostring(verifiedWidth) .. "; widthExact=" .. tostring(verifiedExact) ..
                "; continuing with fresh station geometry=true")
            local continueOk, continueError = pcall(convert, entity, true)
            if not continueOk then
                emit("Intelligent Cargo Station: post-widen specialization ERROR; " .. tostring(continueError))
            end
        end)
        if not applyOk or applyResult == false then
            emit("Intelligent Cargo Station: widening APPLY DISPATCH FAILED; applyOk=" ..
                tostring(applyOk) .. "; result=" .. tostring(applyResult))
        end
        return
    end

    local widenPlan = nil
    local widthReady = true
    -- ASE's width formula is hi + 9; width 99 therefore permits i <= 90.
    local expansionHardIMax = TARGET_WIDTH - 9
    emit("Intelligent Cargo Station: width target resolved before expansion; currentWidth=" ..
        tostring(currentWidth) .. "; widthExact=" .. tostring(widthExact) ..
        "; targetWidth=" .. tostring(TARGET_WIDTH) ..
        "; wideningPlanned=" .. tostring(type(widenPlan) == "table") ..
        "; expansionHardIMax=" .. tostring(expansionHardIMax))

    -- Expansion planner: append any remaining required cargo platforms.
    -- This only mutates an in-memory copy. No proposal/command is created here.
    local missing = {}
    for _, className in ipairs(CLASS_ORDER) do
        local n = math.max(0, demand[className] - existingSpecialized[className] - universalAssigned[className])
        if n > 0 then missing[#missing + 1] = { name = className, count = n } end
    end

    local function planExpansion(sourceModules)
        if not widthReady then return nil, "target_station_width_unavailable" end
        local projected = {}
        for id, entry in pairs(sourceModules) do projected[id] = entry end
        local cargoTemplate, trackTemplate, trackI
        for id, entry in pairs(projected) do
            local decoded = layout.decode(id)
            local resource = layout.entryName(entry)
            if decoded and decoded.kind == "platform_cargo" and type(resource) == "string" then
                cargoTemplate = cargoTemplate or resource
            elseif decoded and decoded.kind == "track" and type(resource) == "string" then
                trackTemplate = trackTemplate or resource
            end
        end
        if cargoTemplate == nil then return nil, "no_existing_cargo_asset_template" end
        if trackTemplate == nil then return nil, "no_existing_track_asset_template" end
        -- Normalize a specialized sample (e.g. *_goods.module) back to its era base
        -- before adding the requested specialization suffix.
        local cargoBase = normalizeCargoResource(cargoTemplate)
        if not isUniversalCargoResource(cargoBase) then
            return nil, "cargo_asset_template_could_not_be_normalized:" .. tostring(cargoTemplate)
        end
        local trackAsset = ops.retargetTrack(con, trackTemplate)
        local lo, slotHi = ops.stationLimits(con)
        local curLo, curHi = layout.occupiedRange(projected)
        local _, info = layout.read(projected)
        if lo == nil or curHi == nil or info.jMin == nil or info.jMax == nil then
            return nil, "station_slot_or_j_range_unavailable"
        end
        local buildingCols = ops.buildingColumns(con, projected)
        local addedCargo, addedTrack, pairRows = 0, 0, {}

        -- The first new platform also needs a two-column track gap from the
        -- station's existing rightmost cargo platform. Previously tracks were
        -- only added after each new platform, leaving this boundary unconnected.
        local rightmostCargoI
        for id in pairs(projected) do
            local d = layout.decode(id)
            if d and d.kind == "platform_cargo" then
                rightmostCargoI = rightmostCargoI and math.max(rightmostCargoI, d.i) or d.i
            end
        end
        if rightmostCargoI ~= nil then
            for offset = 2, 3 do
                local desiredTrackI = rightmostCargoI + offset
                local complete = true
                for _, j in ipairs(PLATFORM_SEGMENTS) do
                    if not layout.trackAt(projected, desiredTrackI, j) then
                        complete = false
                        break
                    end
                end
                if not complete then
                    local trackModules, trackReport = layout.planInsert(projected, desiredTrackI - 1, {
                        kind = "track",
                        asset = trackAsset,
                        side = "right",
                        jFrom = PLATFORM_SEGMENTS[1],
                        jTo = PLATFORM_SEGMENTS[#PLATFORM_SEGMENTS],
                        slotIMin = lo, slotIMax = expansionHardIMax,
                        hardIMax = expansionHardIMax,
                        curMin = select(1, layout.occupiedRange(projected)),
                        curMax = select(2, layout.occupiedRange(projected)),
                        buildingCols = buildingCols,
                    })
                    if not trackReport or not trackReport.ok then
                        return nil, "boundary_track_insert_failed_at_i=" .. tostring(desiredTrackI) ..
                            ":" .. tostring(trackReport and trackReport.reason)
                    end
                    if (trackReport.droppedBuildings or 0) > 0 then
                        return nil, "boundary_track_insert_would_drop_buildings_at_i=" .. tostring(desiredTrackI)
                    end
                    local insertedTrackI
                    for _, id in ipairs(trackReport.added or {}) do
                        local d = layout.decode(id)
                        if d and d.kind == "track" then insertedTrackI = d.i end
                    end
                    if insertedTrackI ~= desiredTrackI then
                        return nil, "boundary_track_insert_wrong_column:expected=" .. tostring(desiredTrackI) ..
                            ";actual=" .. tostring(insertedTrackI)
                    end
                    projected = trackModules
                    addedTrack = addedTrack + 1
                end
                for _, j in ipairs(PLATFORM_SEGMENTS) do
                    if not layout.trackAt(projected, desiredTrackI, j) then
                        return nil, "boundary_track_column_incomplete:i=" .. tostring(desiredTrackI) ..
                            ";j=" .. tostring(j)
                    end
                end
            end
            curLo, curHi = layout.occupiedRange(projected)
        end

        for _, row in ipairs(missing) do
            for _ = 1, row.count do
                local anchor = select(2, layout.occupiedRange(projected))
                local cargoModules, cargoReport = layout.planInsert(projected, anchor, {
                    kind = "platform_cargo",
                    asset = string.gsub(cargoBase, "%.module$", CLASS_SUFFIX[row.name] .. ".module"),
                    side = "right",
                    jFrom = PLATFORM_SEGMENTS[1],
                    jTo = PLATFORM_SEGMENTS[#PLATFORM_SEGMENTS],
                    slotIMin = lo, slotIMax = expansionHardIMax,
                    hardIMax = expansionHardIMax,
                    curMin = curLo, curMax = curHi,
                    buildingCols = buildingCols,
                })
                if not cargoReport or not cargoReport.ok then
                    return nil, "cargo_insert_failed:" .. tostring(cargoReport and cargoReport.reason)
                end
                if (cargoReport.droppedBuildings or 0) > 0 then return nil, "cargo_insert_would_drop_buildings" end
                local cargoI
                for _, id in ipairs(cargoReport.added or {}) do
                    local d = layout.decode(id)
                    if d and d.kind == "platform_cargo" then cargoI = cargoI and math.min(cargoI, d.i) or d.i end
                end
                if cargoI == nil then return nil, "cargo_insert_added_no_platform_slots" end
                projected = cargoModules
                addedCargo = addedCargo + 1
                -- Keep two consecutive track columns between newly added cargo
                -- platforms. A cargo platform spans two i-columns; therefore its
                -- first track is at cargoI+2 and the second at cargoI+3.
                -- Reuse a complete existing track column, otherwise insert exactly
                -- at the required coordinate (planInsert absorbs an empty column).
                local trackColumns = {}
                for offset = 2, 3 do
                    local desiredTrackI = cargoI + offset
                    local complete = true
                    for _, j in ipairs(PLATFORM_SEGMENTS) do
                        if not layout.trackAt(projected, desiredTrackI, j) then
                            complete = false
                            break
                        end
                    end
                    if not complete then
                        local trackModules, trackReport = layout.planInsert(projected, desiredTrackI - 1, {
                            kind = "track",
                            asset = trackAsset,
                            side = "right",
                            jFrom = PLATFORM_SEGMENTS[1],
                            jTo = PLATFORM_SEGMENTS[#PLATFORM_SEGMENTS],
                            slotIMin = lo, slotIMax = expansionHardIMax,
                            hardIMax = expansionHardIMax,
                            curMin = select(1, layout.occupiedRange(projected)),
                            curMax = select(2, layout.occupiedRange(projected)),
                            buildingCols = buildingCols,
                        })
                        if not trackReport or not trackReport.ok then
                            local detail = trackReport and trackReport.detail
                            local detailText = ""
                            if type(detail) == "table" then
                                for key, value in pairs(detail) do
                                    detailText = detailText .. ";" .. tostring(key) .. "=" .. tostring(value)
                                end
                            end
                            return nil, "track_insert_failed_at_i=" .. tostring(desiredTrackI) ..
                                ":" .. tostring(trackReport and trackReport.reason) .. detailText
                        end
                        if (trackReport.droppedBuildings or 0) > 0 then
                            return nil, "track_insert_would_drop_buildings_at_i=" .. tostring(desiredTrackI)
                        end
                        local insertedTrackI
                        for _, id in ipairs(trackReport.added or {}) do
                            local d = layout.decode(id)
                            if d and d.kind == "track" then insertedTrackI = d.i end
                        end
                        if insertedTrackI ~= desiredTrackI then
                            return nil, "track_insert_wrong_column:expected=" .. tostring(desiredTrackI) ..
                                ";actual=" .. tostring(insertedTrackI)
                        end
                        projected = trackModules
                        addedTrack = addedTrack + 1
                    end
                    for _, j in ipairs(PLATFORM_SEGMENTS) do
                        if not layout.trackAt(projected, desiredTrackI, j) then
                            return nil, "track_column_incomplete:i=" .. tostring(desiredTrackI) ..
                                ";j=" .. tostring(j)
                        end
                    end
                    trackColumns[#trackColumns + 1] = desiredTrackI
                end
                local overlap = layout.findOverlap(projected)
                if overlap and #overlap > 0 then return nil, "overlap:" .. table.concat(overlap, "|") end
                for _, trackI in ipairs(trackColumns) do
                    local lone = layout.findLoneTrack(projected, trackI)
                    if lone ~= nil then return nil, "lone_track:" .. lone end
                end
                local _, projectedHi = layout.occupiedRange(projected)
                if projectedHi > expansionHardIMax then
                    return nil, "station_width_limit_exceeded:occupiedHi=" .. tostring(projectedHi) ..
                        ";hardIMax=" .. tostring(expansionHardIMax) .. ";targetWidth=" .. tostring(TARGET_WIDTH)
                end
                local cargoSlotIds, trackSlotIds = {}, {}
                for _, j in ipairs(PLATFORM_SEGMENTS) do
                    cargoSlotIds[#cargoSlotIds + 1] = tostring(CARGO_BASE + 1000 * cargoI + 10 * j)
                end
                for _, trackI in ipairs(trackColumns) do
                    for _, j in ipairs(PLATFORM_SEGMENTS) do
                        trackSlotIds[#trackSlotIds + 1] = tostring(8400000 + 1000 * trackI + 10 * j)
                    end
                end
                pairRows[#pairRows + 1] = row.name .. "@cargoI=" .. tostring(cargoI) ..
                    ";trackI=[" .. table.concat(trackColumns, ",") .. "];cargoSlots=[" .. table.concat(cargoSlotIds, ",") ..
                    "];trackSlots=[" .. table.concat(trackSlotIds, ",") .. "]"
                curLo, curHi = layout.occupiedRange(projected)
            end
        end
        return { modules = projected, cargo = addedCargo, tracks = addedTrack, rows = pairRows,
            hardIMax = expansionHardIMax, currentSlotMax = slotHi }
    end

    local expansion, expansionError
    if #missing > 0 then expansion, expansionError = planExpansion(newModules) end
    local demandBreakdown = {}
    for _, className in ipairs(CLASS_ORDER) do
        demandBreakdown[#demandBreakdown + 1] = className ..
            ":demand=" .. tostring(demand[className]) ..
            ";specialized=" .. tostring(existingSpecialized[className]) ..
            ";universalAssigned=" .. tostring(universalAssigned[className]) ..
            ";missing=" .. tostring(math.max(0, demand[className] - existingSpecialized[className] - universalAssigned[className]))
    end
    emit("Intelligent Cargo Station: expansion demand breakdown; " .. table.concat(demandBreakdown, " | "))
    local missingText = {}
    for _, row in ipairs(missing) do missingText[#missingText + 1] = row.name .. "=" .. tostring(row.count) end
    if #missing == 0 then
        emit("Intelligent Cargo Station: expansion PLAN; no additional platforms required.")
    elseif expansion == nil then
        emit("Intelligent Cargo Station: expansion PLAN FAILED; missing={" .. table.concat(missingText, ";") ..
            "}; reason=" .. tostring(expansionError) .. "; expansionOnlyInMemory=true; expansionNotApplied=true")
    else
        emit("Intelligent Cargo Station: expansion PLAN READY; missing={" .. table.concat(missingText, ";") ..
            "}; newCargoPlatforms=" .. tostring(expansion.cargo) ..
            "; newTrackColumns=" .. tostring(expansion.tracks) ..
            "; pairs=[" .. table.concat(expansion.rows, ",") ..
            "]; currentSlotMax=" .. tostring(expansion.currentSlotMax) ..
            "; plannedHardIMax=" .. tostring(expansion.hardIMax) ..
            "; targetWidth=" .. tostring(TARGET_WIDTH) ..
            "; everyNewPlatformHasAdjacentTrack=true; expansionPlanOnlyInMemory=true")
    end

    if #missing > 0 and expansion == nil then
        emit("Intelligent Cargo Station: rebuild aborted; required platform expansion is not valid; reason=" ..
            tostring(expansionError) .. "; no partial specialization applied.")
        return
    end
    if expansion ~= nil then
        newModules = expansion.modules
        emit("Intelligent Cargo Station: expansion APPLY READY; cargoPlatforms=" ..
            tostring(expansion.cargo) .. "; trackColumns=" .. tostring(expansion.tracks) ..
            "; allPairsAdjacent=true")
    elseif conversions == 0 then
        emit("Intelligent Cargo Station: specialization SKIPPED; no conversion or expansion required.")
        return
    end

    local beforeCount = countModules(modules)
    local expectedCount, expectedSignature = countModules(newModules), signature(newModules)

    -- The station has already been widened in a separate rebuild. Apply platform
    -- specialization and any planned platform/track expansion together here.
    local newParams, rollbackParams, targetConstruction = nil, nil, nil
    if type(widenPlan) == "table" then
        newParams = widenPlan.newParams
        targetConstruction = widenPlan.report and widenPlan.report.res
        rollbackParams = widenPlan.rollback and widenPlan.rollback.params
        if type(newParams) ~= "table" or type(rollbackParams) ~= "table"
            or type(targetConstruction) ~= "string" or targetConstruction == "" then
            emit("Intelligent Cargo Station: specialization aborted; ASE width plan is incomplete.")
            return
        end
    elseif widenPlan == false then
        emit("Intelligent Cargo Station: specialization aborted; target width could not be planned.")
        return
    else
        local prepOk, prepError = pcall(function()
            emitCritical("rebuild preparation; requesting params.")
            local paramsResult = ops.getRebuildParams(con)
            if type(paramsResult) ~= "table" then
                error("getRebuildParams_returned_" .. type(paramsResult))
            end
            newParams = paramsResult
            emitCritical("rebuild preparation; params received.")
            rollbackParams = {}
            for key, value in pairs(paramsResult) do rollbackParams[key] = value end
            emitCritical("rebuild preparation; rollback params copied.")
            targetConstruction = con.fileName
            emitCritical("rebuild preparation; construction=" .. tostring(targetConstruction))
            if type(targetConstruction) ~= "string" or targetConstruction == "" then
                error("current_construction_resource_unavailable")
            end
        end)
        if not prepOk then
            emitCritical("specialization aborted; rebuild preparation ERROR: " .. tostring(prepError))
            return
        end
    end
    emitCritical("module metadata resolution BEGIN; modules=" .. tostring(countModules(newModules)))
    local metadataCallOk, metadataOk, metadataCount, metadataMissing = pcall(attachModuleMetadata, newModules)
    if not metadataCallOk then
        emitCritical("specialization aborted; module metadata resolver ERROR: " .. tostring(metadataOk))
        return
    end
    if not metadataOk then
        emitCritical("specialization aborted; module metadata resolution failed; resolved=" ..
            tostring(metadataCount) .. "; missing=[" .. table.concat(metadataMissing, ",") .. "]")
        return
    end
    emitCritical("module metadata prepared; entries=" .. tostring(metadataCount))

    newParams.modules = newModules
    rollbackParams.modules = modules

    local proposalOk, proposal = pcall(
        api.engine.util.proposal.createProposalReplaceConstruction,
        conEntity, newParams, targetConstruction
    )
    if not proposalOk or proposal == nil then
        emit("Intelligent Cargo Station: specialization aborted; proposal failed: " .. tostring(proposal)); return
    end
    local plan = {
        ok = true, mode = "module", proposal = proposal,
        report = { action = "module_and_expansion", atI = universal[1] and universal[1].i or -1,
            addedCargoPlatforms = expansion and expansion.cargo or 0,
            addedTrackColumns = expansion and expansion.tracks or 0 },
        conEntity = conEntity, conFile = targetConstruction or con.fileName, rawEntity = entity,
        oldModules = modules, rollback = { entity = conEntity, params = rollbackParams },
    }
    emit("Intelligent Cargo Station: rebuild plan; currentWidth=" .. tostring(currentWidth) ..
        "; targetWidth=99; wideningPlanned=" .. tostring(type(widenPlan) == "table") ..
        "; targetConstruction=" .. tostring(targetConstruction or con.fileName) ..
        "; aseForwardDist=" .. tostring(newParams.aseForwardDist))
    local applyOk, applyResult = pcall(ops.apply, plan, function(success, rolledBack)
        local status, details = "FAILED", "commandSuccess=" .. tostring(success) .. "; rolledBack=" .. tostring(rolledBack)
        if success == true and rolledBack ~= true then
            local newEntity = resolve(entity) or conEntity
            local after = component(newEntity, api.type.ComponentType.CONSTRUCTION)
            if after and after.params and type(after.params.modules) == "table" then
                local afterModules = after.params.modules
                local afterCount = countModules(afterModules)
                local preserved = afterCount == expectedCount and signature(afterModules) == expectedSignature
                local afterWidth, afterWidthExact = ops.stationWidthLimit(newEntity)
                local widthVerified = afterWidth == TARGET_WIDTH and afterWidthExact == true
                status = (preserved and widthVerified) and "VERIFIED" or "VERIFY_FAILED"
                details = details .. "; modulesBefore=" .. tostring(beforeCount) ..
                    "; modulesExpected=" .. tostring(expectedCount) ..
                    "; modulesAfter=" .. tostring(afterCount) ..
                    "; moduleSnapshotMatchesPlan=" .. tostring(preserved) ..
                    "; widthAfter=" .. tostring(afterWidth) ..
                    "; widthExact=" .. tostring(afterWidthExact) ..
                    "; widthVerified=" .. tostring(widthVerified)
            else
                status = "VERIFY_FAILED"; details = details .. "; postBuildConstructionUnreadable=true"
            end
        end
        emit("Intelligent Cargo Station: specialization RESULT " .. status .. "; " .. details)
        emit("Intelligent Cargo Station: specialization END.")
    end)
    if not applyOk or applyResult == false then
        emit("Intelligent Cargo Station: specialization APPLY FAILED; applyOk=" .. tostring(applyOk) .. "; result=" .. tostring(applyResult))
    end
end

local recipe = constructionReactUtil.RegisterCustomSelectorBasedActionRecipe(
    "IntelligentCargoStationSpecializeAction",
    {
        isAvailable = function(_params) return true end,
        filter = function(entity) return resolve(entity) ~= nil end,
        onHover = function(_params, entity)
            if resolve(entity) == nil then return nil end
            return { param = {
                recipe = constructionReactUtil.SimpleTooltipRecipe,
                param = { message = { message = "Widen the station to 99 when needed, specialize universal cargo platforms, and build any missing cargo platforms with adjacent tracks. Existing specialized platforms and surplus universal platforms remain unchanged." } },
            } }
        end,
        onSelect = function(_params, entity)
            local ok, err = pcall(convert, entity)
            if not ok then emit("Intelligent Cargo Station: specialization callback ERROR; " .. tostring(err)) end
        end,
    }
)

local M = {}
M.getDefinition_specialize = function(constructionDefinition, _repository, _params)
    local icon = "advanced_station_editor::/gui/construction/tools/tool_module_en.tga"
    return {
        resName = constructionDefinition,
        icon = { icon = icon, lockedIcon = icon },
        previewIcon = { icon = "advanced_station_editor::/gui/construction/tools/tool_preview.tga" },
        name = "Specialize cargo platforms",
        description = "Widen the station when needed, specialize universal cargo platforms, and add any missing cargo platforms with adjacent tracks.",
        action = "ACTION_CUSTOM",
        availability = { yearFrom = 0, yearTo = 0 },
        params = {},
        moduleType = "track",
        hudIcons = { componentTypes = { api.type.ComponentType.STATION_GROUP } },
        customAction = { recipe = recipe },
        menuCategory = { categories = { { category = "modules_editor", order = 6040 } } },
    }
end

function data() return M end
return M
