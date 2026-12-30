-- One-shot test conversion: replace the complete liquid cargo platform at i=0 with goods.
-- All other modules, slot IDs and entry fields are preserved verbatim.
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

local TARGET_I = 0
local CARGO_BASE = 6400000
local EXPECTED_J = { -3, -2, -1, 0, 1, 2, 3, 4 }

local function emit(message)
    if ops ~= nil and type(ops.logAlways) == "function" then
        local ok = pcall(ops.logAlways, "icsb-convert-" .. tostring(message), message)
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

local function countModules(modules)
    local n = 0
    for _ in pairs(modules or {}) do n = n + 1 end
    return n
end

local function snapshot(modules)
    local keys, values = {}, {}
    for id, entry in pairs(modules or {}) do
        keys[#keys + 1] = tonumber(id) or id
        local name = layout.entryName(entry)
        local variant = type(entry) == "table" and tostring(entry.variant) or "nil"
        values[tostring(id)] = tostring(name) .. "|" .. variant
    end
    table.sort(keys, function(a, b)
        local na, nb = tonumber(a), tonumber(b)
        if na ~= nil and nb ~= nil then return na < nb end
        return tostring(a) < tostring(b)
    end)
    local out = {}
    for _, id in ipairs(keys) do
        out[#out + 1] = tostring(id) .. "=" .. values[tostring(id)]
    end
    return table.concat(out, ";")
end

local function convert(entity)
    if ops == nil or layout == nil then
        emit("Intelligent Cargo Station: convert unavailable; Advanced Station Editor modules could not be loaded.")
        return
    end

    local conEntity = resolve(entity)
    if conEntity == nil then
        emit("Intelligent Cargo Station: convert aborted; selected entity is not an editable modular station.")
        return
    end

    local component = getConstruction(conEntity)
    if component == nil then
        emit("Intelligent Cargo Station: convert aborted; station modules could not be read.")
        return
    end

    local oldModules = component.params.modules
    local newModules = {}
    for id, entry in pairs(oldModules) do newModules[id] = entry end

    local targetIds = {}
    local sourceResource = nil
    for _, j in ipairs(EXPECTED_J) do
        local id = CARGO_BASE + 1000 * TARGET_I + 10 * j
        local entry = oldModules[id]
        local decoded = layout.decode(id)
        local name = layout.entryName(entry)
        if entry == nil or decoded == nil or decoded.kind ~= "platform_cargo"
            or decoded.i ~= TARGET_I or decoded.j ~= j then
            emit("Intelligent Cargo Station: convert aborted; target platform is incomplete; missing/invalid slot=" .. tostring(id))
            return
        end
        if type(name) ~= "string" or not string.match(name, "_liquid%.module$") then
            emit("Intelligent Cargo Station: convert aborted; target platform is not entirely liquid; slot=" .. tostring(id) .. "; resource=" .. tostring(name))
            return
        end
        if sourceResource == nil then sourceResource = name
        elseif sourceResource ~= name then
            emit("Intelligent Cargo Station: convert aborted; target platform has mixed module resources.")
            return
        end
        targetIds[#targetIds + 1] = id
    end

    local targetResource = string.gsub(sourceResource, "_liquid%.module$", "_goods.module")
    if targetResource == sourceResource or not string.match(targetResource, "_goods%.module$") then
        emit("Intelligent Cargo Station: convert aborted; could not derive goods module resource from " .. tostring(sourceResource))
        return
    end

    for _, id in ipairs(targetIds) do
        local oldEntry = oldModules[id]
        local newEntry = {}
        if type(oldEntry) == "table" then
            for key, value in pairs(oldEntry) do newEntry[key] = value end
        end
        newEntry.name = targetResource
        if newEntry.variant == nil then
            emit("Intelligent Cargo Station: convert aborted; target slot has no variant; slot=" .. tostring(id))
            return
        end
        newModules[id] = newEntry
    end

    local beforeCount = countModules(oldModules)
    local beforeSignature = snapshot(oldModules)
    local expectedSignature = snapshot(newModules)

    emit(string.format(
        "Intelligent Cargo Station: convert PLAN READY; platformI=%d; slots=%d; from=%s; to=%s; modules=%d",
        TARGET_I, #targetIds, tostring(sourceResource), tostring(targetResource), beforeCount
    ))

    local newParams = ops.getRebuildParams(component)
    if type(newParams) ~= "table" then
        emit("Intelligent Cargo Station: convert aborted; complete rebuild parameters could not be read.")
        return
    end
    newParams.modules = newModules

    local rollbackParams = ops.getRebuildParams(component)
    if type(rollbackParams) ~= "table" then
        emit("Intelligent Cargo Station: convert aborted; rollback parameters could not be read.")
        return
    end
    rollbackParams.modules = oldModules

    local proposalOk, proposal = pcall(function()
        return api.engine.util.proposal.createProposalReplaceConstruction(conEntity, newParams, nil)
    end)
    if not proposalOk or proposal == nil then
        emit("Intelligent Cargo Station: convert aborted; rebuild proposal could not be created; error=" .. tostring(proposal))
        return
    end

    local plan = {
        ok = true,
        mode = "module",
        proposal = proposal,
        report = { action = "module", atI = TARGET_I },
        conEntity = conEntity,
        conFile = component.fileName,
        rawEntity = entity,
        oldModules = oldModules,
        rollback = { entity = conEntity, params = rollbackParams },
    }

    local applyOk, applyResult = pcall(ops.apply, plan, function(success, rolledBack)
        local status = "FAILED"
        local details = "commandSuccess=" .. tostring(success) .. "; rolledBack=" .. tostring(rolledBack)

        if success == true and rolledBack ~= true then
            local newEntity = resolve(entity) or conEntity
            local newComponent = getConstruction(newEntity)
            if newComponent ~= nil then
                local afterModules = newComponent.params.modules
                local countPreserved = countModules(afterModules) == beforeCount
                local contentPreserved = snapshot(afterModules) == expectedSignature
                local convertedSlots = 0
                for _, id in ipairs(targetIds) do
                    local name = layout.entryName(afterModules[id])
                    if name == targetResource then convertedSlots = convertedSlots + 1 end
                end
                local verified = countPreserved and contentPreserved and convertedSlots == #targetIds
                status = verified and "VERIFIED" or "VERIFY_FAILED"
                details = details
                    .. "; modulesBefore=" .. tostring(beforeCount)
                    .. "; modulesAfter=" .. tostring(countModules(afterModules))
                    .. "; nonTargetAndTargetEntriesPreserved=" .. tostring(contentPreserved)
                    .. "; convertedSlots=" .. tostring(convertedSlots)
                    .. "; expectedSlots=" .. tostring(#targetIds)
            else
                status = "VERIFY_FAILED"
                details = details .. "; postBuildConstructionUnreadable=true"
            end
        end

        emit("Intelligent Cargo Station: convert RESULT " .. status .. "; " .. details)
        emit("Intelligent Cargo Station: convert END.")
    end)

    if not applyOk or applyResult == false then
        emit("Intelligent Cargo Station: convert APPLY FAILED; applyOk=" .. tostring(applyOk)
            .. "; result=" .. tostring(applyResult))
    end
end

local recipe = constructionReactUtil.RegisterCustomSelectorBasedActionRecipe(
    "IntelligentCargoStationConvertTestAction",
    {
        isAvailable = function(_params) return true end,
        filter = function(entity) return resolve(entity) ~= nil end,
        onHover = function(_params, entity)
            if resolve(entity) == nil then return nil end
            return {
                param = {
                    recipe = constructionReactUtil.SimpleTooltipRecipe,
                    param = { message = { message = "TEST: Convert the complete liquid cargo platform at i=0 to goods. Other modules are preserved." } },
                },
            }
        end,
        onSelect = function(_params, entity)
            local ok, err = pcall(convert, entity)
            if not ok then
                emit("Intelligent Cargo Station: convert callback ERROR; " .. tostring(err))
            end
        end,
    }
)

local M = {}
M.getDefinition_convert_test = function(constructionDefinition, _repository, _params)
    return {
        resName = constructionDefinition,
        icon = {
            icon = "advanced_station_editor::/gui/construction/tools/tool_copy_en.tga",
            lockedIcon = "advanced_station_editor::/gui/construction/tools/tool_copy_en.tga",
        },
        previewIcon = { icon = "advanced_station_editor::/gui/construction/tools/tool_preview.tga" },
        name = "TEST: Convert liquid platform to goods",
        description = "Test conversion of the complete cargo platform at i=0. All other modules are verified unchanged.",
        action = "ACTION_CUSTOM",
        availability = { yearFrom = 0, yearTo = 0 },
        params = {},
        moduleType = "track",
        hudIcons = { componentTypes = { api.type.ComponentType.STATION_GROUP } },
        customAction = { recipe = recipe },
        menuCategory = { categories = { { category = "modules_editor", order = 6020 } } },
    }
end

function data()
    return M
end

return M
