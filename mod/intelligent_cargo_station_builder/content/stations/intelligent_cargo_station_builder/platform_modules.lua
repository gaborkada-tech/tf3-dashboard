-- Applies per-platform cargo specializations to the Advanced Station Builder layout.
-- The base ASB layout currently uses one specialization for every cargo platform.
-- This wrapper keeps its slot geometry/building logic and only changes cargo module names.

local platformModules = {}

local MODULES = "::/stations/rail/modular_station/"
local SPECIALIZATION = { "", "_liquid", "_bulk", "_flatbed", "_goods" }

function platformModules.build(plan, specializationByPlatform)
    assert(type(plan) == "table" and type(plan.rows) == "table", "station layout plan is required")

    local layout = require "advanced_station_builder::/stations/advanced_station_builder/layout.lua"
    local modules = layout.modules(plan)
    local era = "era_" .. layout.era(plan.settings.year)
    local platformIndex = 0

    for _, row in ipairs(plan.rows) do
        if row.kind == "platform" and plan.settings.cargo then
            platformIndex = platformIndex + 1
            local specialization = tonumber(specializationByPlatform and specializationByPlatform[platformIndex]) or 1
            specialization = math.max(1, math.min(5, math.floor(specialization)))
            for segment = plan.firstSegment, plan.lastSegment do
                local slot = 6400000 + 1000 * row.row + 10 * segment
                modules[slot] = MODULES .. "platform_cargo_" .. era .. SPECIALIZATION[specialization] .. ".module"
            end
        end
    end

    return modules, platformIndex
end

return platformModules
