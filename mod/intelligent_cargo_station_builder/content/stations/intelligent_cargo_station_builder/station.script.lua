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

local function describeCaptureParams(value, maxDepth, maxEntries)
    maxDepth = maxDepth or 2
    maxEntries = maxEntries or 20

    local function describe(item, depth, seen)
        local itemType = type(item)
        if itemType ~= "table" then
            if itemType == "string" then
                return string.format("%q", item)
            end
            if itemType == "number" or itemType == "boolean" or itemType == "nil" then
                return tostring(item)
            end
            return "<" .. itemType .. ">"
        end

        if seen[item] then
            return "<cycle>"
        end
        if depth >= maxDepth then
            return "<table:depth-limit>"
        end

        seen[item] = true
        local entries = {}
        local count = 0
        for key, nestedValue in pairs(item) do
            count = count + 1
            if count > maxEntries then
                entries[#entries + 1] = "...<entry-limit>"
                break
            end
            local keyText = type(key) == "string" and key or tostring(key)
            entries[#entries + 1] = keyText .. "=" .. describe(nestedValue, depth + 1, seen)
        end
        seen[item] = nil
        table.sort(entries)
        return "{" .. table.concat(entries, ",") .. "}"
    end

    return "type=" .. type(value) .. " " .. describe(value, 0, {})
end

local templateCallbackDiagnosticLogged = false

local function diagnoseTemplateCallback(captureParams)
    if templateCallbackDiagnosticLogged then
        return
    end
    templateCallbackDiagnosticLogged = true

    print("Intelligent Cargo Station: template callback captureParams: "
        .. describeCaptureParams(captureParams, 2, 20))

    local ok, available, positionOrError = pcall(function()
        if type(api) ~= "table" or type(api.gui) ~= "table" then
            return false, "api.gui unavailable"
        end
        if type(api.gui.mouse) ~= "table" then
            return false, "api.gui.mouse unavailable"
        end
        if type(api.gui.mouse.hasTerrainPosition) ~= "function"
                or type(api.gui.mouse.getTerrainPosition) ~= "function" then
            return false, "mouse terrain-position functions unavailable"
        end
        if not api.gui.mouse.hasTerrainPosition() then
            return false, "mouse has no terrain position"
        end
        return true, api.gui.mouse.getTerrainPosition()
    end)

    if not ok then
        print("Intelligent Cargo Station: template callback GUI probe failed: " .. tostring(available))
    elseif not available then
        print("Intelligent Cargo Station: template callback GUI probe: " .. tostring(positionOrError))
    else
        local position = positionOrError
        if type(position) == "table" then
            print("Intelligent Cargo Station: template callback mouse position: "
                .. describeCaptureParams(position, 1, 10))
        else
            print("Intelligent Cargo Station: template callback mouse position type="
                .. type(position) .. ", value=" .. tostring(position))
        end
    end
end

local previewReadDiagnosticLogged = false

local function placementCenter(captureParams)
    if not previewReadDiagnosticLogged then
        previewReadDiagnosticLogged = true
        print("Intelligent Cargo Station: captureParams: " .. describeCaptureParams(captureParams))
    end

    -- Construction template callbacks run in the GUI Lua state. api.engine is
    -- not exposed there; read the current placement anchor from the GUI mouse.
    local ok, available, positionOrError = pcall(function()
        if type(api) ~= "table" or type(api.gui) ~= "table"
                or type(api.gui.mouse) ~= "table" then
            return false, "api.gui.mouse unavailable"
        end
        if type(api.gui.mouse.hasTerrainPosition) ~= "function"
                or type(api.gui.mouse.getTerrainPosition) ~= "function" then
            return false, "mouse terrain-position functions unavailable"
        end
        if not api.gui.mouse.hasTerrainPosition() then
            return false, "mouse has no terrain position"
        end
        return true, api.gui.mouse.getTerrainPosition()
    end)

    if not ok then
        print("Intelligent Cargo Station: GUI terrain position read failed: " .. tostring(available))
        return nil
    end
    if not available then
        print("Intelligent Cargo Station: GUI terrain position unavailable: " .. tostring(positionOrError))
        return nil
    end

    local position = positionOrError
    if type(position) ~= "table"
            or type(position.x) ~= "number"
            or type(position.y) ~= "number"
            or type(position.z) ~= "number" then
        print("Intelligent Cargo Station: GUI terrain position has unexpected format: "
            .. describeCaptureParams(position, 1, 10))
        return nil
    end

    print(string.format("Intelligent Cargo Station: terrain position read: (%.3f, %.3f, %.3f)",
        position.x, position.y, position.z))
    return { x = position.x, y = position.y, z = position.z }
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
    diagnoseTemplateCallback(captureParams)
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
