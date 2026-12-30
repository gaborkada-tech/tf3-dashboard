-- Builds the intelligent cargo entry from ASB's own cargo menu definition.
-- Reusing the ASB definition keeps its track, throat, building and snapping options.

local asbMenu = require "advanced_station_builder::/stations/advanced_station_builder/menu.lua"
local menu = {}

local function copy(value, seen)
    if type(value) ~= "table" then return value end
    seen = seen or {}
    if seen[value] then return seen[value] end
    local result = {}
    seen[value] = result
    for key, item in pairs(value) do
        result[copy(key, seen)] = copy(item, seen)
    end
    return result
end

local function cargoRangeParam()
    local values, numbers = {}, {}
    for step = 1, 40 do
        local multiplier = step / 4
        values[#values + 1] = string.format("%.2fx", multiplier)
        numbers[#numbers + 1] = multiplier
    end
    return {
        key = "maranggCargoRangeMultiplier",
        name = _("Cargo range"),
        tooltip = _("Catchment multiplier used by gabri_cargo_catchment_1. The same value is used when finding nearby industries and towns."),
        values = values,
        numbers = numbers,
        defaultIndex = 8,
        uiType = "Slider",
        location = "Toolbar",
        displayMode = "Vertical",
        group = "maranggCargoRange",
        yearFrom = 0,
        yearTo = 0,
        postConstructionModifiable = false,
    }
end

function menu.cargo()
    local desc = copy(asbMenu.cargo())

    desc.description.name = _("Intelligent Cargo Station")
    desc.description.description = _("Plans cargo platform specializations from nearby industries and town demand. Uses the Advanced Station Builder layout and passthrough tracks.")
    desc.menuCategory.categories[1].order = 3020

    -- 320 m is eight 40 m sections. Building size and position are fixed by
    -- the callback: large main building, centered, with matching side buildings.
    -- Rebuild the parameter array instead of mutating the ASB copy in place.
    local filteredParams = {}
    local paramKeys = {}
    for _, param in ipairs(desc.params or {}) do
        if param.key ~= "buildingChoice" and param.key ~= "buildingPosition" then
            if param.key == "length" then
                param.defaultIndex = 7
            end
            filteredParams[#filteredParams + 1] = param
            paramKeys[#paramKeys + 1] = tostring(param.key)
        end
    end
    desc.params = filteredParams
    print("[Intelligent Cargo Station] menu params: " .. table.concat(paramKeys, ", "))
    desc.params[#desc.params + 1] = cargoRangeParam()
    desc.createTemplateScript = {
        fileName = "intelligent_cargo_station_builder::/stations/intelligent_cargo_station_builder/station.script@cargoTemplateFn",
        params = {},
    }
    return desc
end

return menu
