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

local function callMouseMethod(mouse, methodName)
    local method = mouse and mouse[methodName]
    if type(method) ~= "function" then
        return false, "missing api.gui.mouse." .. methodName
    end

    -- Mouse is a record in the 40444 GUI API. Depending on the Lua binding,
    -- record methods may be exposed as bound functions or as methods needing
    -- the record as their first argument. Try the explicit receiver first.
    local ok, value = pcall(method, mouse)
    if ok then return true, value end

    local fallbackOk, fallbackValue = pcall(method)
    if fallbackOk then return true, fallbackValue end
    return false, tostring(value) .. "; no-receiver call: " .. tostring(fallbackValue)
end

local function placementCenter()
    local mouse = api and api.gui and api.gui.mouse
    if not mouse then
        print("Intelligent Cargo Station: api.gui.mouse is unavailable in the template callback.")
        return nil
    end

    local availableOk, available = callMouseMethod(mouse, "hasTerrainPosition")
    if not availableOk then
        print("Intelligent Cargo Station: hasTerrainPosition failed: " .. tostring(available))
        return nil
    end
    if not available then return nil end

    local positionOk, position = callMouseMethod(mouse, "getTerrainPosition")
    if not positionOk then
        print("Intelligent Cargo Station: getTerrainPosition failed: " .. tostring(position))
        return nil
    end
    if not position or type(position.x) ~= "number" or type(position.y) ~= "number" then
        print("Intelligent Cargo Station: getTerrainPosition returned an invalid Vec3f.")
        return nil
    end
    return { x = position.x, y = position.y }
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
    local center = placementCenter()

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
