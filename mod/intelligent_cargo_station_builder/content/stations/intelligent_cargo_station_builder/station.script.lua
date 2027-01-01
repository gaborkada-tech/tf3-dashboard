-- Game adapter for the intelligent cargo station template.
-- The initial construction uses a standard ASB cargo layout. The intelligent
-- demand analysis and platform specialization run after the station is built.

local layout = require "advanced_station_builder::/stations/advanced_station_builder/layout.lua"
local stationPlan = require "intelligent_cargo_station_builder::/stations/intelligent_cargo_station_builder/station_plan.lua"
local stationTemplate = require "intelligent_cargo_station_builder::/stations/intelligent_cargo_station_builder/station_template.lua"

local function copy(source)
    local result = {}
    for key, value in pairs(source or {}) do
        result[key] = value
    end
    return result
end

local function stationParams(params)
    -- Always use the large main building centered along the platforms.
    -- station_plan.lua adds the matching cargo side buildings.
    local result = copy(params)
    result.buildingChoice = 4
    result.buildingPosition = 2
    return result
end

local function cargoTemplateFn(captureParams, params)
    params = params or {}
    local buildParams = stationParams(params)

    -- Do not inspect the preview position or plan demand around the mouse.
    -- The station is analyzed and specialized from its actual built position
    -- and catchment data by the post-build specialization workflow.
    local initialLayout = layout.plan(layout.CARGO, buildParams)
    stationPlan.addLargeCargoSideBuildings(initialLayout)

    local initialPlan = {
        layout = initialLayout,
        modules = layout.modules(initialLayout),
    }

    return stationTemplate.build(initialPlan, buildParams)
end

function data()
    return {
        cargoTemplateFn = cargoTemplateFn,
    }
end
