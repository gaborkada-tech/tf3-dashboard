-- Turns facility-level terminal requirements into an ordered platform assignment.
-- The caller must provide the platform limit discovered from the active station layout/mods;
-- this module deliberately has no hard-coded vanilla limit.

local platformPlan = {}

local ORDER = {
    { key = "liquid", specialization = 2 },
    { key = "bulk", specialization = 3 },
    { key = "flatbed", specialization = 4 },
    { key = "goods", specialization = 5 },
}

function platformPlan.build(terminalPlan, maxPlatforms)
    assert(type(terminalPlan) == "table", "terminal plan is required")
    assert(type(maxPlatforms) == "number" and maxPlatforms >= 0,
        "maxPlatforms must be supplied by the station layout")

    maxPlatforms = math.floor(maxPlatforms)
    local result = {
        maxPlatforms = maxPlatforms,
        requiredPlatforms = tonumber(terminalPlan.totalTerminals) or 0,
        specializationByPlatform = {},
        platformCounts = {},
        capacityShortage = 0,
        omittedBySpecialization = {},
    }

    local nextPlatform = 1
    for _, item in ipairs(ORDER) do
        local count = tonumber(terminalPlan.terminalCounts and terminalPlan.terminalCounts[item.key]) or 0
        count = math.max(0, math.floor(count))
        result.platformCounts[item.key] = math.min(count, math.max(0, maxPlatforms - nextPlatform + 1))
        result.omittedBySpecialization[item.key] = 0

        for _ = 1, count do
            if nextPlatform <= maxPlatforms then
                result.specializationByPlatform[nextPlatform] = item.specialization
                nextPlatform = nextPlatform + 1
            else
                result.omittedBySpecialization[item.key] = result.omittedBySpecialization[item.key] + 1
            end
        end
    end

    result.allocatedPlatforms = nextPlatform - 1
    result.capacityShortage = math.max(0, result.requiredPlatforms - result.allocatedPlatforms)
    result.fits = result.capacityShortage == 0
    return result
end

return platformPlan
