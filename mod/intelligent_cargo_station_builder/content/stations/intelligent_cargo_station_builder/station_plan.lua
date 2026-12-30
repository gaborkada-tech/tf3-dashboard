-- Combines nearby cargo analysis, terminal allocation and the ASB modular layout.
-- This is a planning API; construction-menu/template integration is a separate step.

local stationPlan = {}

function stationPlan.build(center, radius, params, kind, maxPlatforms)
    assert(type(params) == "table", "construction params are required")
    assert(type(maxPlatforms) == "number" and maxPlatforms >= 0,
        "maxPlatforms must be supplied by the active station implementation")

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

    local allocated = platformPlan.build(analysis.terminalPlan, maxPlatforms)
    local modules, layoutPlatformCount = platformModules.build(
        layoutPlan, allocated.specializationByPlatform
    )

    return {
        analysis = analysis,
        layout = layoutPlan,
        platformPlan = allocated,
        modules = modules,
        layoutPlatformCount = layoutPlatformCount,
        fits = layoutPlan.fits and allocated.fits
            and allocated.allocatedPlatforms <= layoutPlatformCount,
        diagnostics = {
            layoutProblem = layoutPlan.problem,
            requiredPlatforms = allocated.requiredPlatforms,
            availablePlatforms = math.min(maxPlatforms, layoutPlatformCount),
            allocatedPlatforms = allocated.allocatedPlatforms,
            capacityShortage = math.max(
                allocated.capacityShortage,
                allocated.allocatedPlatforms - layoutPlatformCount,
                0
            ),
        },
    }
end

return stationPlan
