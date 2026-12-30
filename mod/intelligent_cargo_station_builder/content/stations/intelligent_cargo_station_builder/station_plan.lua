-- Combines nearby cargo analysis, terminal allocation and the ASB modular layout.
-- The physical platform count is derived from the actual layout rows, not a vanilla
-- hard-coded limit. An optional caller limit can impose a stricter mod/config limit.

local stationPlan = {}

function stationPlan.build(center, radius, params, kind, maxPlatforms)
    assert(type(params) == "table", "construction params are required")
    assert(maxPlatforms == nil or (type(maxPlatforms) == "number" and maxPlatforms >= 0),
        "maxPlatforms must be nil or a non-negative number")

    local planner = require(
        "intelligent_cargo_station_builder::/stations/intelligent_cargo_station_builder/planner.lua"
    )
    local platformPlan = require(
        "intelligent_cargo_station_builder::/stations/intelligent_cargo_station_builder/platform_plan.lua"
    )
    local platformModules = require(
        "intelligent_cargo_station_builder::/stations/intelligent_cargo_station_builder/platform_modules.lua"
    )
    local layout = require "advanced_station_builder::/stations/advanced_station_builder/layout.lua"

    local analysis = planner.plan(center, radius)
    local layoutPlan = layout.plan(kind or layout.CARGO, params)

    -- Count the cargo platforms actually produced by this layout/settings
    -- combination. This automatically accounts for track count, passthrough
    -- rows, building placement and the ASB grid-fit calculation.
    local _, layoutPlatformCount = platformModules.build(layoutPlan, {})
    local availablePlatforms = layoutPlatformCount
    if maxPlatforms ~= nil then
        availablePlatforms = math.min(availablePlatforms, math.floor(maxPlatforms))
    end

    local allocated = platformPlan.build(analysis.terminalPlan, availablePlatforms)
    local modules, verifiedPlatformCount = platformModules.build(
        layoutPlan, allocated.specializationByPlatform
    )

    return {
        analysis = analysis,
        layout = layoutPlan,
        platformPlan = allocated,
        modules = modules,
        layoutPlatformCount = verifiedPlatformCount,
        fits = layoutPlan.fits and allocated.fits
            and allocated.allocatedPlatforms <= verifiedPlatformCount,
        diagnostics = {
            layoutProblem = layoutPlan.problem,
            requiredPlatforms = allocated.requiredPlatforms,
            availablePlatforms = availablePlatforms,
            allocatedPlatforms = allocated.allocatedPlatforms,
            capacityShortage = math.max(
                allocated.capacityShortage,
                allocated.allocatedPlatforms - verifiedPlatformCount,
                0
            ),
        },
    }
end

return stationPlan
