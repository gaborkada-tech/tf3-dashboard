-- Spatial cargo demand analysis for game build 40444.
-- Keeps facility-level cargo flows; platform specialization is resolved by a separate layer.

local planner = {}

local function component(entity, componentType)
    if not entity or entity < 0 then return nil end
    return api.engine.getComponent(entity, componentType)
end

local function entityPosition(entity)
    local bv = component(entity, api.type.ComponentType.BOUNDING_VOLUME)
    if not bv or not bv.bbox then return nil end
    local min, max = bv.bbox.min, bv.bbox.max
    return { x = (min.x + max.x) * 0.5, y = (min.y + max.y) * 0.5 }
end

local function distanceSquared(a, b)
    local dx, dy = a.x - b.x, a.y - b.y
    return dx * dx + dy * dy
end

local function appendUnique(target, seen, cargoId)
    if type(cargoId) ~= "number" or cargoId <= 0 or seen[cargoId] then return end
    seen[cargoId] = true
    target[#target + 1] = cargoId
end

local function stockCargo(stock, target, seen)
    if not stock then return end
    appendUnique(target, seen, stock.cargoType)
    local set = stock.cargoTypes
    if type(set) == "table" then
        for key, value in pairs(set) do
            if type(key) == "number" then appendUnique(target, seen, key) end
            if type(value) == "number" then appendUnique(target, seen, value) end
        end
    end
end

local function yearlyValue(fn, stockListEntity, cargoId)
    if type(fn) ~= "function" then return nil end
    local ok, value = pcall(fn, stockListEntity, cargoId)
    if ok and type(value) == "number" then return value end
    return nil
end

local function industryNeeds(entity)
    local industry = component(entity, api.type.ComponentType.INDUSTRY)
    if not industry or not industry.stockList or industry.stockList < 0 then return nil end
    local stockList = component(industry.stockList, api.type.ComponentType.STOCK_LIST)
    if not stockList then return nil end

    local inputs, outputs, inputSeen, outputSeen = {}, {}, {}, {}
    for _, stock in pairs(stockList.stocks or {}) do
        if stock.type == api.type.StockListType.InputStock then
            stockCargo(stock, inputs, inputSeen)
        elseif stock.type == api.type.StockListType.OutputStock then
            stockCargo(stock, outputs, outputSeen)
        end
    end

    -- Rules cover cases where a production chain has alternative inputs or outputs.
    -- getInputsOutputsFromRules returns two arrays of cargo-type arrays; iterate the
    -- values in both dimensions (not the numeric table keys).
    local ok, ruleInputs, ruleOutputs = pcall(
        api.engine.util.getInputsOutputsFromRules, industry.stockList
    )
    if ok then
        for _, group in pairs(ruleInputs or {}) do
            for _, cargoId in pairs(group or {}) do
                appendUnique(inputs, inputSeen, cargoId)
            end
        end
        for _, group in pairs(ruleOutputs or {}) do
            for _, cargoId in pairs(group or {}) do
                appendUnique(outputs, outputSeen, cargoId)
            end
        end
    end

    local inputFlows, outputFlows = {}, {}
    for _, cargoId in ipairs(inputs) do
        inputFlows[#inputFlows + 1] = {
            cargoType = cargoId,
            maxPerYear = yearlyValue(api.engine.util.getCargoMaxConsumptionPerYear,
                industry.stockList, cargoId),
        }
    end
    for _, cargoId in ipairs(outputs) do
        outputFlows[#outputFlows + 1] = {
            cargoType = cargoId,
            maxPerYear = yearlyValue(api.engine.util.getCargoMaxProductionPerYear,
                industry.stockList, cargoId),
        }
    end

    return {
        entity = entity,
        stockList = industry.stockList,
        inputs = inputs,
        outputs = outputs,
        inputFlows = inputFlows,
        outputFlows = outputFlows,
    }
end

local function townNeeds(entity)
    local town = component(entity, api.type.ComponentType.TOWN)
    if not town then return nil end
    local needs, seen, byDistrict = {}, {}, {}
    for districtIndex, district in pairs(town.cargoNeeds or {}) do
        local districtNeeds = {}
        for _, need in pairs(district or {}) do
            if type(need) == "table" then
                local cargoId, amount = need[1], need[2]
                appendUnique(needs, seen, cargoId)
                if type(cargoId) == "number" and cargoId > 0 then
                    districtNeeds[#districtNeeds + 1] = {
                        cargoType = cargoId,
                        amount = type(amount) == "number" and amount or nil,
                    }
                end
            end
        end
        if #districtNeeds > 0 then
            byDistrict[#byDistrict + 1] = {
                district = districtIndex,
                needs = districtNeeds,
            }
        end
    end
    return { entity = entity, needs = needs, needsByDistrict = byDistrict }
end

function planner.analyze(center, radius)
    assert(type(center) == "table" and type(center.x) == "number" and type(center.y) == "number",
        "center must contain numeric x and y")
    assert(type(radius) == "number" and radius > 0, "radius must be positive")

    local result = {
        center = { x = center.x, y = center.y },
        radius = radius,
        industries = {},
        towns = {},
        counts = { industries = 0, towns = 0 },
    }
    local radius2 = radius * radius

    local function collect(componentType, consumer, target)
        local entities = api.engine.util.octree.findEntitiesInCircle(
            { x = center.x, y = center.y }, radius, componentType
        ) or {}
        for _, entity in ipairs(entities) do
            local p = entityPosition(entity)
            if p and distanceSquared(center, p) <= radius2 then
                local record = consumer(entity)
                if record then target[#target + 1] = record end
            end
        end
    end

    collect(api.type.ComponentType.INDUSTRY, industryNeeds, result.industries)
    collect(api.type.ComponentType.TOWN, townNeeds, result.towns)
    result.counts.industries = #result.industries
    result.counts.towns = #result.towns
    return result
end

-- Complete analysis pipeline: spatial discovery followed by facility-level terminal planning.
function planner.plan(center, radius)
    local analysis = planner.analyze(center, radius)
    local terminalPlan = require(
        "intelligent_cargo_station_builder::/stations/intelligent_cargo_station_builder/terminal_plan.lua"
    )
    analysis.terminalPlan = terminalPlan.build(analysis)
    return analysis
end

return planner
