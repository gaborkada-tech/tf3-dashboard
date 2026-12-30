-- One-shot, guarded widening action for an already-built modular cargo station.
-- Reuses Advanced Station Editor's proven rebuild path and verifies the result.
local constructionReactUtil = ug_require "::/gui/construction/construction_react_util.tl"

local ops
local layout

local function loadModule(path)
    local ok, value = pcall(function() return ug_require(path) end)
    if ok and type(value) == "table" then return value end
    ok, value = pcall(function() return require(path) end)
    if ok and type(value) == "table" then return value end
    return nil
end

ops = loadModule("advanced_station_editor::/bg_editor/bg_ops.lua")
layout = loadModule("advanced_station_editor::/bg_editor/bg_layout.lua")

local TARGET_WIDTH = 99

local function log(message)
    if ops ~= nil and type(ops.logAlways) == "function" then
        local ok = pcall(ops.logAlways, "icsb-widen-" .. tostring(message), message)
        if ok then return end
    end
    print(message)
end

local function resolve(entity)
    if ops == nil then return nil end
    local ok, con = pcall(ops.toConstructionEntity, entity)
    if not ok or con == nil then return nil end
    local validOk, valid = pcall(ops.isEditableStation, con)
    if not validOk or not valid then return nil end
    return con
end

local function getConstruction(conEntity)
    local ok, component = pcall(api.engine.getComponent, conEntity, api.type.ComponentType.CONSTRUCTION)
    if not ok or component == nil or type(component.params) ~= "table"
        or type(component.params.modules) ~= "table" then
        return nil
    end
    return component
end

local function moduleSnapshot(modules)
    local keys = {}
    local entries = {}
    for id, entry in pairs(modules or {}) do
        keys[#keys + 1] = tonumber(id) or id
        local name = nil
        if layout ~= nil and type(layout.entryName) == "function" then
            local ok, value = pcall(layout.entryName, entry)
            if ok and value ~= nil then name = tostring(value) end
        end
        if name == nil then
            if type(entry) == "table" then name = tostring(entry.name)
            else name = tostring(entry) end
        end
        local variant = type(entry) == "table" and tostring(entry.variant) or "nil"
        entries[tostring(id)] = name .. "|" .. variant
    end
    table.sort(keys, function(a, b) return tonumber(a) < tonumber(b) end)
    local signature = {}
    for _, id in ipairs(keys) do
        signature[#signature + 1] = tostring(id) .. "=" .. tostring(entries[tostring(id)])
    end
    return #keys, table.concat(signature, ";")
end

local function widen(entity)
    if ops == nil or layout == nil then
        log("Intelligent Cargo Station: widen unavailable; Advanced Station Editor modules could not be loaded.")
        return
    end

    local conEntity = resolve(entity)
    if conEntity == nil then
        log("Intelligent Cargo Station: widen aborted; selected entity is not an editable modular station.")
        return
    end

    local component = getConstruction(conEntity)
    if component == nil then
        log("Intelligent Cargo Station: widen aborted; station modules could not be read.")
        return
    end

    local oldWidth, exact = ops.stationWidthLimit(conEntity)
    local oldCount, oldSignature = moduleSnapshot(component.params.modules)
    local used = ops.stationUsedColumns(component.params.modules)

    log(string.format(
        "Intelligent Cargo Station: widen BEGIN; entity=%s; oldWidth=%s; widthExact=%s; usedColumns=%s; modules=%d; targetWidth=%d",
        tostring(conEntity), tostring(oldWidth), tostring(exact), tostring(used), oldCount, TARGET_WIDTH
    ))

    if oldWidth ~= nil and exact == true and oldWidth == TARGET_WIDTH then
        log("Intelligent Cargo Station: widen SKIPPED; station is already at width 99.")
        return
    end

    local planOk, plan = pcall(ops.planWiden, conEntity, TARGET_WIDTH, { rawEntity = entity })
    if not planOk or type(plan) ~= "table" or plan.ok ~= true then
        local reason = planOk and type(plan) == "table" and plan.reason or tostring(plan)
        log("Intelligent Cargo Station: widen PLAN FAILED; reason=" .. tostring(reason))
        if ops.playBuildSfx ~= nil then pcall(ops.playBuildSfx, false, "widen") end
        return
    end

    log(string.format(
        "Intelligent Cargo Station: widen PLAN READY; from=%s; to=%s; usedColumns=%s; resource=%s",
        tostring(plan.report and plan.report.currentWidth),
        tostring(TARGET_WIDTH),
        tostring(plan.report and plan.report.used),
        tostring(plan.report and plan.report.res)
    ))

    local applyOk, applyResult = pcall(ops.apply, plan, function(success, rolledBack)
        local status = "FAILED"
        local details = "commandSuccess=" .. tostring(success) .. "; rolledBack=" .. tostring(rolledBack)

        if success == true and rolledBack ~= true then
            local newEntity = resolve(entity) or conEntity
            local newComponent = getConstruction(newEntity)
            if newComponent ~= nil then
                local newCount, newSignature = moduleSnapshot(newComponent.params.modules)
                local newWidth, newExact = ops.stationWidthLimit(newEntity)
                local modulesPreserved = newCount == oldCount and newSignature == oldSignature
                local widthVerified = newWidth == TARGET_WIDTH and newExact == true
                status = (modulesPreserved and widthVerified) and "VERIFIED" or "VERIFY_FAILED"
                details = details
                    .. "; newWidth=" .. tostring(newWidth)
                    .. "; widthExact=" .. tostring(newExact)
                    .. "; modulesBefore=" .. tostring(oldCount)
                    .. "; modulesAfter=" .. tostring(newCount)
                    .. "; modulesPreserved=" .. tostring(modulesPreserved)
            else
                status = "VERIFY_FAILED"
                details = details .. "; postBuildConstructionUnreadable=true"
            end
        end

        log("Intelligent Cargo Station: widen RESULT " .. status .. "; " .. details)
        log("Intelligent Cargo Station: widen END.")
    end)

    if not applyOk or applyResult == false then
        log("Intelligent Cargo Station: widen APPLY FAILED; applyOk=" .. tostring(applyOk)
            .. "; result=" .. tostring(applyResult))
    end
end

local recipe = constructionReactUtil.RegisterCustomSelectorBasedActionRecipe(
    "IntelligentCargoStationWidenAction",
    {
        isAvailable = function(_params) return true end,
        filter = function(entity) return resolve(entity) ~= nil end,
        onHover = function(_params, entity)
            if resolve(entity) == nil then return nil end
            return {
                param = {
                    recipe = constructionReactUtil.SimpleTooltipRecipe,
                    param = { message = { message = "Widen this built cargo station to 99. Existing modules will be checked after rebuilding." } },
                },
            }
        end,
        onSelect = function(_params, entity)
            local ok, err = pcall(widen, entity)
            if not ok then
                log("Intelligent Cargo Station: widen callback ERROR; " .. tostring(err))
            end
        end,
    }
)

local M = {}
M.getDefinition_widen = function(constructionDefinition, _repository, _params)
    return {
        resName = constructionDefinition,
        icon = {
            icon = "advanced_station_editor::/gui/construction/tools/tool_widen_en.tga",
            lockedIcon = "advanced_station_editor::/gui/construction/tools/tool_widen_en.tga",
        },
        previewIcon = { icon = "advanced_station_editor::/gui/construction/tools/tool_preview.tga" },
        name = "Widen cargo station to 99",
        description = "Rebuild the selected modular station with width 99, preserving and verifying its existing modules.",
        action = "ACTION_CUSTOM",
        availability = { yearFrom = 0, yearTo = 0 },
        params = {},
        moduleType = "track",
        hudIcons = { componentTypes = { api.type.ComponentType.STATION_GROUP } },
        customAction = { recipe = recipe },
        menuCategory = { categories = { { category = "modules_editor", order = 6010 } } },
    }
end

function data()
    return M
end

return M
