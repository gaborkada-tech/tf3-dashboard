-- Combines nearby cargo analysis, terminal allocation and the ASB modular layout.
-- The physical platform count is derived from the actual layout rows, not a vanilla
-- hard-coded limit. An optional caller limit can impose a stricter mod/config limit.

local stationPlan = {}

-- ASB's menu normally couples its large main building with the Default
-- building arrangement. The intelligent builder selects the large main
-- building explicitly (buildingChoice=4), then restores the matching side
-- buildings here so that the main building size does not depend on track count.
local function addLargeCargoSideBuildings(plan, layout)
    if not plan.settings.cargo or plan.settings.buildingSize ~= 3
        or plan.settings.buildings ~= layout.SINGLE or #plan.mains ~= 1 then
        return
    end

    local center = (plan.yMin + plan.yMax) / 2
    local sides = layout.sideBuildings(plan.settings, plan.variant, center)
    local half = plan.halfWidth
    local low, high = center - half, center + half
    for _, building in ipairs(sides) do
        low = math.min(low, building.middle - building.half)
        high = math.max(high, building.middle + building.half)
    end

    local shift = 0
    if plan.settings.buildingPosition == layout.LEFT_END then
        shift = plan.yMax - high
    elseif plan.settings.buildingPosition == layout.RIGHT_END then
        shift = plan.yMin - low
    end

    local main = plan.mains[1]
    main.y = center + shift
    -- Large main-building slot: SIZE_CODE[3] = 1 in ASB layout.lua.
    main.id = 3400000 + 3000 * plan.firstRow + main.y + 1

    for _, building in ipairs(sides) do
        building.y = building.y + shift
        building.middle = building.middle + shift
        building.id = 3400000 + 3000 * plan.firstRow + building.y + building.code
    end
    plan.sides = sides
end

function stationPlan.addLargeCargoSideBuildings(plan)
    local layout = require "advanced_station_builder::/stations/advanced_station_builder/layout.lua"
    addLargeCargoSideBuildings(plan, layout)
    return plan
end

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
    local stationKind = kind or layout.CARGO

    -- Choose the smallest track count that provides the number of platforms
    -- required by nearby facilities. The station length remains controlled by
    -- the existing length parameter and is not changed here.
    local requiredPlatforms = math.max(1, tonumber(analysis.terminalPlan.totalTerminals) or 0)
    local selectedParams = copy(params)
    local selectedLayout = nil
    for tracks = 1, layout.MAX_TRACKS[stationKind] do
        local candidateParams = copy(params)
        candidateParams.tracks = tracks
        local candidateLayout = layout.plan(stationKind, candidateParams)
        if candidateLayout.fits then
            local count = 0
            for _, row in ipairs(candidateLayout.rows) do
                if row.kind == "platform" then count = count + 1 end
            end
            if count >= requiredPlatforms then
                selectedParams.tracks = tracks
                selectedLayout = candidateLayout
                break
            end
        end
    end

    -- If the requested demand exceeds the station grid, use the widest valid
    -- layout; the existing allocation logic will report the remaining shortage.
    if not selectedLayout then
        selectedParams.tracks = layout.widestTracks(stationKind, params)
        selectedLayout = layout.plan(stationKind, selectedParams)
    end

    local layoutPlan = selectedLayout
    stationPlan.addLargeCargoSideBuildings(layoutPlan)

    -- Count the cargo platforms actually produced by this layout/settings
    -- combination. This accounts for track count, passthrough rows, building
    -- placement and the ASB grid-fit calculation.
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
