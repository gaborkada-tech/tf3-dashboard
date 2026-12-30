-- Converts nearby facilities' cargo needs into station terminal requirements.
-- CargoClassId is an integer in build 40444; resolve it through the resource repository
-- and classify by the resource's stable tag, never by tostring(id).

local terminalPlan = {}

local SPECIALIZATIONS = {
    liquid = 2,
    bulk = 3,
    flatbed = 4,
    goods = 5,
}

local function cargoClasses(cargoType)
    local ok, classes = pcall(CargoUtil.getCargoClassesOfType, cargoType)
    if not ok or type(classes) ~= "table" then
        return nil, "cargo class lookup failed"
    end
    return classes
end

local function cargoClassTag(classId)
    if not api.res or not api.res.cargoClassRep then return nil end
    local ok, cargoClass = pcall(api.res.cargoClassRep.get, classId)
    if not ok or type(cargoClass) ~= "table" then return nil end
    if type(cargoClass.tag) == "string" and cargoClass.tag ~= "" then
        return string.lower(cargoClass.tag)
    end
    return nil
end

local function specializationForClass(classId)
    local tag = cargoClassTag(classId)
    if not tag then return nil, tostring(classId) end
    -- Exact tag matching is intentional: unknown/custom classes must not be
    -- silently assigned to an unrelated terminal specialization.
    return SPECIALIZATIONS[tag], tag
end

local function specializationsForCargo(cargoType)
    local classes, err = cargoClasses(cargoType)
    if not classes then return {}, { tostring(cargoType) .. ": " .. err } end
    local result, seen, unknown = {}, {}, {}
    for _, classId in pairs(classes) do
        local specialization, tag = specializationForClass(classId)
        if specialization then
            if not seen[specialization] then
                seen[specialization] = true
                result[#result + 1] = specialization
            end
        else
            unknown[#unknown + 1] = tag or tostring(classId)
        end
    end
    table.sort(result)
    return result, unknown
end

local function facilityRequirements(facility, cargoTypes, role)
    local required, seenCargo, unknown = {}, {}, {}
    for _, cargoType in ipairs(cargoTypes or {}) do
        if not seenCargo[cargoType] then
            seenCargo[cargoType] = true
            local specs, unresolved = specializationsForCargo(cargoType)
            for _, specialization in ipairs(specs) do required[specialization] = true end
            for _, className in ipairs(unresolved) do
                unknown[#unknown + 1] = {
                    cargoType = cargoType,
                    class = className,
                }
            end
        end
    end

    local terminals = {}
    for specialization in pairs(required) do
        terminals[#terminals + 1] = specialization
    end
    table.sort(terminals)
    return {
        entity = facility.entity,
        role = role,
        cargoTypes = cargoTypes or {},
        specializations = terminals,
        terminalCount = #terminals,
        unresolvedClasses = unknown,
    }
end

function terminalPlan.build(analysis)
    assert(type(analysis) == "table", "analysis result is required")
    local result = {
        facilities = {},
        terminalCounts = { liquid = 0, bulk = 0, flatbed = 0, goods = 0 },
        totalTerminals = 0,
        unresolved = {},
    }

    local function add(record)
        result.facilities[#result.facilities + 1] = record
        for _, specialization in ipairs(record.specializations) do
            local key = specialization == 2 and "liquid"
                or specialization == 3 and "bulk"
                or specialization == 4 and "flatbed"
                or specialization == 5 and "goods"
            if key then result.terminalCounts[key] = result.terminalCounts[key] + 1 end
        end
        result.totalTerminals = result.totalTerminals + record.terminalCount
        for _, item in ipairs(record.unresolvedClasses) do
            result.unresolved[#result.unresolved + 1] = {
                entity = record.entity,
                role = record.role,
                cargoType = item.cargoType,
                class = item.class,
            }
        end
    end

    for _, industry in ipairs(analysis.industries or {}) do
        local cargoTypes, seen = {}, {}
        for _, cargoType in ipairs(industry.inputs or {}) do
            if not seen[cargoType] then seen[cargoType] = true; cargoTypes[#cargoTypes + 1] = cargoType end
        end
        for _, cargoType in ipairs(industry.outputs or {}) do
            if not seen[cargoType] then seen[cargoType] = true; cargoTypes[#cargoTypes + 1] = cargoType end
        end
        add(facilityRequirements(industry, cargoTypes, "industry"))
    end

    for _, town in ipairs(analysis.towns or {}) do
        add(facilityRequirements(town, town.needs or {}, "town"))
    end

    return result
end

return terminalPlan
