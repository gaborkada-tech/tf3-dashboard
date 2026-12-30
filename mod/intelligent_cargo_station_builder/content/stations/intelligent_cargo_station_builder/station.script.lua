-- Game adapter for the intelligent cargo station template.
-- The construction template callback runs in the GUI state; the current mouse
-- terrain position is the only supported world-space placement anchor exposed
-- by the 40444 GUI API.

local layout = require "advanced_station_builder::/stations/advanced_station_builder/layout.lua"
local stationPlan = require "intelligent_cargo_station_builder::/stations/intelligent_cargo_station_builder/station_plan.lua"
local stationTemplate = require "intelligent_cargo_station_builder::/stations/intelligent_cargo_station_builder/station_template.lua"

local BASE_CARGO_RADIUS = 200
local RANGE_PARAM = "maranggCargoRangeMultiplier"

local function copy(source)
    local result = {}
    for key, value in pairs(source or {}) do
        result[key] = value
    end
    return result
end

local function describeCaptureParams(value)
    if type(value) ~= "table" then
        return "type=" .. type(value) .. ", value=" .. tostring(value)
    end

    local keys = {}
    for key, item in pairs(value) do
        local description = tostring(key) .. "=" .. type(item)
        if type(item) == "number" or type(item) == "string" or type(item) == "boolean" then
            description = description .. "(" .. tostring(item) .. ")"
        elseif type(item) == "table" then
            local nested = {}
            for nestedKey, nestedValue in pairs(item) do
                local nestedDescription = tostring(nestedKey) .. ":" .. type(nestedValue)
                if type(nestedValue) == "number" or type(nestedValue) == "string"
                    or type(nestedValue) == "boolean" then
                    nestedDescription = nestedDescription .. "=" .. tostring(nestedValue)
                end
                nested[#nested + 1] = nestedDescription
            end
            table.sort(nested)
            description = description .. "{" .. table.concat(nested, ",") .. "}"
        end
        keys[#keys + 1] = description
    end
    table.sort(keys)
    return "type=table {" .. table.concat(keys, ", ") .. "}"
end

local previewReadDiagnosticLogged = false

local function placementCenter(captureParams)
    if not previewReadDiagnosticLogged then
        previewReadDiagnosticLogged = true
        print("Intelligent Cargo Station: captureParams: " .. describeCaptureParams(captureParams))
    end

    local ok, result, readError = pcall(function()
        local scriptEntity = api.engine.system.gameScriptSystem.getEntityForGameScript(
            "advanced_station_builder::/stations/advanced_station_builder/links.gs.lua"
        )
        if scriptEntity == nil then
            return nil, "ASB GameScript entity not found"
        end
        local component = api.engine.getComponent(scriptEntity, api.type.ComponentType.GAME_SCRIPT)
        if component == nil or type(component.state) ~= "table" then
            return nil, "ASB GAME_SCRIPT component/state unavailable"
        end
        local position = component.state.previewPosition
        if type(position) ~= "table"
                or type(position.x) ~= "number"
                or type(position.y) ~= "number"
                or type(position.z) ~= "number" then
            return nil, "previewPosition not stored in ASB GameScript state"
        end
        return { x = position.x, y = position.y, z = position.z }
    end)

    if not ok then
        print("Intelligent Cargo Station: ASB preview state read failed: " .. tostring(result))
        return nil
    end
    if type(result) ~= "table" then
        print("Intelligent Cargo Station: ASB preview state unavailable: " .. tostring(readError or "unknown reason"))
        return nil
    end

    print(string.format("Intelligent Cargo Station: ASB preview position read: (%.3f, %.3f, %.3f)",
        result.x, result.y, result.z))
    return result
end

local function stationParams(params)
    -- The UI intentionally exposes no building selector: always use the
    -- large main building centered along the platforms. station_plan.lua adds
    -- the matching cargo side buildings for this ASB layout.
    local result = copy(params)
    result.buildingChoice = 4
    result.buildingPosition = 2
    return result
end

local function cargoTemplateFn(captureParams, params)
    params = params or {}
    local buildParams = stationParams(params)
    local center = placementCenter(captureParams)

    if not center then
        -- Keep the menu usable if the mouse is not over valid terrain yet.
        -- This is a plain ASB layout, not a falsely positioned analysis.
        print("Intelligent Cargo Station: terrain position unavailable; using an unplanned cargo layout.")
        local fallbackLayout = layout.plan(layout.CARGO, buildParams)
        stationPlan.addLargeCargoSideBuildings(fallbackLayout)
        local fallbackPlan = {
            layout = fallbackLayout,
            modules = layout.modules(fallbackLayout),
        }
        return stationTemplate.build(fallbackPlan, buildParams)
    end

    local multiplier = tonumber(params[RANGE_PARAM]) or 2
    multiplier = math.max(0.25, math.min(10, multiplier))
    local radius = BASE_CARGO_RADIUS * multiplier

    local plan = stationPlan.build(center, radius, buildParams, layout.CARGO)
    -- Keep the station and its separate passthrough-track construction in sync
    -- with the automatically selected platform/track count.
    buildParams.tracks = plan.layout.settings.tracks
    print(string.format(
        "Intelligent Cargo Station: center=(%.1f, %.1f), radius=%.1f m, industries=%d, towns=%d, terminals=%d, platforms=%d/%d.",
        center.x, center.y, radius,
        plan.analysis.counts.industries,
        plan.analysis.counts.towns,
        plan.platformPlan.requiredPlatforms,
        plan.platformPlan.allocatedPlatforms,
        plan.diagnostics.availablePlatforms
    ))

    if not plan.fits then
        print(string.format(
            "Intelligent Cargo Station: platform capacity short by %d; required %d, available %d.",
            plan.diagnostics.capacityShortage,
            plan.diagnostics.requiredPlatforms,
            plan.diagnostics.availablePlatforms
        ))
    end

    return stationTemplate.build(plan, buildParams)
end

function data()
    return {
        cargoTemplateFn = cargoTemplateFn,
    }
end
