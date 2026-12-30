-- Builds the construction descriptor for an intelligent cargo station.
--
-- Planning (including nearby-facility analysis and per-platform module
-- assignment) is kept separate from the game callback adapter.

local stationTemplate = {}

local STATION = "::/stations/rail/modular_station/modular_station.con"
local ASB_TRACKS = "advanced_station_builder::/stations/advanced_station_builder/tracks_cargo.con"

local function copy(value, seen)
    if type(value) ~= "table" then
        return value
    end

    seen = seen or {}
    if seen[value] then
        return seen[value]
    end

    local result = {}
    seen[value] = result
    for key, item in pairs(value) do
        result[copy(key, seen)] = copy(item, seen)
    end
    return result
end

function stationTemplate.build(plan, params)
    assert(type(plan) == "table", "station plan is required")
    assert(type(plan.layout) == "table", "layout plan is required")
    assert(type(plan.modules) == "table", "station modules are required")
    assert(type(params) == "table", "construction params are required")

    -- Preserve every construction parameter, including values owned by other
    -- mods (notably maranggCargoRangeMultiplier). A deep copy also prevents
    -- downstream construction code from mutating a nested caller-owned table.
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
            -- The ASB track update script must receive the same effective
            -- layout settings as the station (especially the forced large
            -- main building), while retaining every third-party parameter.
            params = copy(params),
        }
    end

    return { constructions = constructions }
end

return stationTemplate
