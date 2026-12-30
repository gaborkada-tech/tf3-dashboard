-- Builds the construction descriptor for an intelligent cargo station.
--
-- Planning (including the nearby-facility analysis and per-platform module
-- assignment) is deliberately kept separate from the game callback adapter.
-- The adapter must supply a completed station plan; this module does not
-- guess the shape of the game's captureParams argument.

local stationTemplate = {}

local STATION = "::/stations/rail/modular_station/modular_station.con"
local ASB_TRACKS = "advanced_station_builder::/stations/advanced_station_builder/tracks_cargo.con"

local function copy(source)
    local result = {}
    for key, value in pairs(source or {}) do
        result[key] = value
    end
    return result
end

function stationTemplate.build(plan, params)
    assert(type(plan) == "table", "station plan is required")
    assert(type(plan.layout) == "table", "layout plan is required")
    assert(type(plan.modules) == "table", "station modules are required")
    assert(type(params) == "table", "construction params are required")

    local stationParams = copy(params)

    -- ASB's mod.script.lua uses this marker to avoid snapping the station's
    -- own track edges to the separately generated passthrough construction.
    stationParams.advancedStationBuilder = 1

    local constructions = {
        {
            constructionFileName = STATION,
            modules = plan.modules,
            params = stationParams,
        },
    }

    local layout = require "advanced_station_builder::/stations/advanced_station_builder/layout.lua"
    local throat = require "advanced_station_builder::/stations/advanced_station_builder/throat.lua"

    -- Keep ASB's separate track construction whenever the layout has
    -- passthrough tracks or a throat. Its cargoTracksFn remains responsible
    -- for generating the actual edges, throat and signals.
    if #layout.passthrough(plan.layout) > 0 or #throat.endsOf(plan.layout, params) > 0 then
        constructions[2] = {
            constructionFileName = ASB_TRACKS,
            modules = {},
        }
    end

    return { constructions = constructions }
end

return stationTemplate
