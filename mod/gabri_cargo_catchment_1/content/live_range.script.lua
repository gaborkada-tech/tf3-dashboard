local range = ug_require "gabri_cargo_catchment_1::/live_range.lua"

local function makeEntry(entity, construction, scope)
    local stations, depots = {}, {}
    for _, station in ipairs(construction.stations or {}) do stations[#stations + 1] = station end
    for _, depot in ipairs(construction.depots or {}) do depots[#depots + 1] = depot end
    return {entity=entity, stations=stations, depots=depots, scope=scope,
        multiplier=range.fromParams(construction.params, scope),
        includeMixed=range.mixedFromParams(construction.params)}
end

local function verifyPending(state)
    local current = state:get()
    local pending = {}
    for _, item in ipairs(current.pending or {}) do
        local function matches(entity)
            if not entity or entity < 0 then return false end
            local construction = api.engine.getComponent(entity, api.type.ComponentType.CONSTRUCTION)
            local params = construction and construction.params
            return params and tonumber(params[range.paramFor(item.scope)]) == item.multiplier
                and ((item.scope == "passenger" or item.scope == "maintenance") or range.mixedFromParams(params) == item.includeMixed)
        end
        local ok, matched = pcall(function()
            if matches(item.entity) then return true end
            for _, station in ipairs(item.stations) do
                if matches(api.engine.system.streetConnectorSystem.getConstructionEntityForStation(station)) then return true end
            end
            for _, depot in ipairs(item.depots or {}) do
                if matches(api.engine.system.streetConnectorSystem.getConstructionEntityForDepot(depot)) then return true end
            end
            return false
        end)
        if ok and matched then
            current.confirmed = (current.confirmed or 0) + 1
        else
            item.attempts = (item.attempts or 0) + 1
            if item.attempts < 20 then pending[#pending + 1] = item
            else
                current.unconfirmed = (current.unconfirmed or 0) + 1
                current.unconfirmedStations = current.unconfirmedStations or {}
                current.unconfirmedStations[#current.unconfirmedStations + 1] = item.entity
            end
        end
    end
    current.pending = pending
    current.busy = (current.nextIndex or 1) <= #(current.queue or {}) or #pending > 0
    state:set(current)
end

local function refreshNext(state)
    local current = state:get()
    local target = (current.queue or {})[current.nextIndex or 1]
    if not target then return end
    local undo = current.batchMode == "undo"
    local entity = undo and range.resolveStation(target) or target
    local scope = current.batchScope
    if undo then scope = target.scope end
    current.nextIndex = (current.nextIndex or 1) + 1
    state:set(current)
    local submitted, undoEntry
    local ok, message = pcall(function()
        if not entity or not range.isRefreshable(entity, undo and target.includeMixed or current.batchIncludeMixed, scope) then return end
        local construction = api.engine.getComponent(entity, api.type.ComponentType.CONSTRUCTION)
        local multiplier = undo and target.multiplier or current.batchMultiplier
        local includeMixed = undo and target.includeMixed or current.batchIncludeMixed == true
        if undo and not range.needsChange(construction, multiplier, includeMixed, scope) then return end
        if undo and (range.fromParams(construction.params, scope) ~= target.appliedMultiplier
            or ((scope == nil or scope == "cargo") and range.mixedFromParams(construction.params) ~= target.appliedMixed)) then return end
        if not undo and current.batchMode == "bulk" then
            undoEntry = makeEntry(entity, construction, scope)
            undoEntry.appliedMultiplier, undoEntry.appliedMixed = multiplier, includeMixed
        end
        local params = range.withMultiplier(construction.params, multiplier, includeMixed, scope)
        local proposal = api.engine.util.proposal.createProposalReplaceConstruction(entity, params)
        if not proposal then error("No refresh proposal") end
        -- Existing harbours can fail native shoreline/collision checks when
        -- rebuilt with the same module layout. Only explicit range edits and
        -- their undo may bypass non-critical placement errors. The engine
        -- still rejects critical errors; automatic migration stays strict.
        local ignoreErrors = false
        if scope ~= "maintenance" and (current.batchMode == "single"
            or current.batchMode == "bulk" or current.batchMode == "undo") then
            local index = api.res.constructionRep.find(construction.fileName)
            local desc = index and index >= 0 and api.res.constructionRep.get(index)
            ignoreErrors = desc ~= nil and desc.updateScript ~= nil
                and range.isWaterScript(desc.updateScript.fileName, construction.fileName) == true
        end
        local stations, depots = {}, {}
        for _, station in ipairs(construction.stations or {}) do stations[#stations + 1] = station end
        for _, depot in ipairs(construction.depots or {}) do depots[#depots + 1] = depot end
        -- Callbacks are disallowed here and the new state need not be visible
        -- until a later simulation update. Submission is not confirmation.
        api.cmd.sendCommand(api.cmd.makeWorldBuildProposalCmd(proposal, nil, ignoreErrors, false, false))
        submitted = {entity=entity, stations=stations, depots=depots, multiplier=multiplier, scope=scope,
            includeMixed=includeMixed, attempts=0}
    end)
    local updated = state:get()
    updated.completed = (updated.completed or 0) + 1
    if not ok then
        updated.failed = updated.failed or {}
        updated.failed[#updated.failed + 1] = entity
        log.warning("Cargo range: could not submit station " .. tostring(entity) .. ": " .. tostring(message))
    elseif submitted then
        updated.pending = updated.pending or {}
        updated.pending[#updated.pending + 1] = submitted
        if undoEntry then
            updated.undoEntries = updated.undoEntries or {}
            updated.undoEntries[#updated.undoEntries + 1] = undoEntry
        end
    else updated.skipped = (updated.skipped or 0) + 1 end
    updated.busy = updated.nextIndex <= #(updated.queue or {}) or #(updated.pending or {}) > 0
    state:set(updated)
end

local function startRefresh(state, multiplier, includeMixed, missingOnly, scope)
    local previous = state:get()
    local queue = range.collectTargets(multiplier, includeMixed, missingOnly, scope)
    state:set({
        multiplier = range.snap(previous.multiplier) or range.default,
        includeMixed = previous.includeMixed == true, parameterVersion = range.parameterVersion,
        passengerMultiplier = range.snap(previous.passengerMultiplier) or 1,
        maintenanceMultiplier = range.snap(previous.maintenanceMultiplier) or 1,
        maintenanceEventsVersion = previous.maintenanceEventsVersion,
        passengerEventsVersion = previous.passengerEventsVersion,
        singleRequestSerial = previous.singleRequestSerial,
        batchScope = scope,
        batchMultiplier = multiplier, batchIncludeMixed = includeMixed == true,
        batchMode = missingOnly and "migration" or "bulk", undoEntries = {},
        queue = queue, nextIndex = 1, total = #queue, completed = 0,
        failed = {}, skipped = 0, pending = {}, confirmed = 0, unconfirmed = 0,
        unconfirmedStations = {}, busy = #queue > 0,
    })
end

local function startOtherBatch(state, queue, mode, multiplier, includeMixed, undoEntries, scope)
    local current = state:get()
    current.queue, current.nextIndex, current.total, current.completed = queue, 1, #queue, 0
    current.failed, current.skipped, current.pending = {}, 0, {}
    current.confirmed, current.unconfirmed, current.unconfirmedStations, current.busy = 0, 0, {}, #queue > 0
    current.batchMode, current.batchMultiplier, current.batchIncludeMixed = mode, multiplier, includeMixed
    current.batchScope = scope
    current.undoEntries = undoEntries or current.undoEntries or {}
    state:set(current)
end

function data()
    return {
        update = function(_, state, _dt)
            if not state:hasEventSubscriptions() or state:get().parameterVersion ~= range.parameterVersion then
                state:subscribeToEvent(range.event)
                state:subscribeToEvent(range.mixedEvent)
                state:subscribeToEvent(range.applyEvent)
                state:subscribeToEvent(range.singleEvent)
                state:subscribeToEvent(range.undoEvent)
            end
            local current = state:get()
            local changed = false
            -- Subscribe new events independently: preserve revision-4 batches and undo.
            if not state:hasEventSubscriptions() or current.passengerEventsVersion ~= 1 then
                state:subscribeToEvent(range.passengerEvent)
                current.passengerEventsVersion = 1
                changed = true
            end
            if not state:hasEventSubscriptions() or current.maintenanceEventsVersion ~= 1 then
                state:subscribeToEvent(range.maintenanceEvent)
                current.maintenanceEventsVersion = 1
                changed = true
            end
            if not range.valid(current.maintenanceMultiplier) then
                current.maintenanceMultiplier = 1
                changed = true
            end
            if not range.valid(current.passengerMultiplier) then
                current.passengerMultiplier = 1
                changed = true
            end
            if not range.valid(current.multiplier) then
                current.multiplier = range.default
                changed = true
            end
            if changed then state:set(current) end
            -- Stamp only unstamped legacy constructions. Never overwrite an
            -- existing station's range on upgrade or continue an old global batch.
            if current.parameterVersion ~= range.parameterVersion then
                startRefresh(state, range.snap(current.multiplier) or range.default, current.includeMixed == true, true)
                current = state:get()
            end
            -- Only explicit Apply to all (or legacy migration) starts a batch.
            -- Its captured settings survive later slider changes and save/reload.
            if current.busy then
                verifyPending(state)
                -- Bounded batches reduce serial delay without rebuilding the
                -- entire map inside one update.
                for _ = 1, 2 do refreshNext(state) end
                local finished = state:get()
                if finished.batchMode == "undo" and not finished.busy
                    and #(finished.failed or {}) == 0 and (finished.unconfirmed or 0) == 0 then
                    finished.undoEntries = {}
                    state:set(finished)
                end
            end
        end,
        handleEvent = function(_, state, _src, id, name, param)
            if id ~= range.id then return end
            local current = state:get()
            local multiplier, includeMixed = range.snap(current.multiplier) or range.default, current.includeMixed == true
            if name == range.maintenanceEvent then
                local value = range.snap(param)
                if not value then return end
                current.maintenanceMultiplier = value
                state:set(current)
                return
            elseif name == range.passengerEvent then
                local value = range.snap(param)
                if not value then return end
                current.passengerMultiplier = value
                state:set(current)
                return
            elseif name == range.event then
                multiplier = range.snap(param)
                if not multiplier then return end
            elseif name == range.mixedEvent then
                if type(param) ~= "boolean" then return end
                includeMixed = param
            elseif name == range.applyEvent then
                multiplier = range.snap(type(param) == "table" and param.multiplier or param)
                if not multiplier then return end
                if type(param) == "table" then
                    if type(param.includeMixed) ~= "boolean" then return end
                    includeMixed = param.includeMixed
                end
                if current.busy then return end
                local scope = type(param) == "table" and param.scope or nil
                if scope ~= nil and scope ~= "cargo" and scope ~= "passenger" and scope ~= "maintenance" then return end
                startRefresh(state, multiplier, includeMixed, false, scope)
                if state:get().busy then refreshNext(state) end
                return
            elseif name == range.singleEvent then
                if type(param) ~= "table" or type(param.entity) ~= "number"
                    or type(param.includeMixed) ~= "boolean" then return end
                local value = range.snap(param.multiplier)
                if not value then return end
                local entity = param.entity
                local scope = param.scope
                if scope ~= nil and scope ~= "cargo" and scope ~= "passenger" and scope ~= "maintenance" then return end
                -- Acknowledge valid requests even if the station changed or
                -- another batch started before the UI command arrived.
                current.singleRequestSerial = (current.singleRequestSerial or 0) + 1
                state:set(current)
                if current.busy then return end
                local construction = api.engine.getComponent(entity, api.type.ComponentType.CONSTRUCTION)
                if not construction or not range.isRefreshable(entity, param.includeMixed, scope) then return end
                if not range.needsChange(construction, value, param.includeMixed, scope) then return end
                startOtherBatch(state, {entity}, "single", value, param.includeMixed, nil, scope)
                refreshNext(state)
                return
            elseif name == range.undoEvent then
                if current.busy or #(current.undoEntries or {}) == 0 then return end
                local queue = current.undoEntries
                startOtherBatch(state, queue, "undo", nil, nil, queue)
                if state:get().busy then refreshNext(state) end
                return
            else return end
            -- These are defaults for placement only. Keep any explicit batch
            -- and its snapshot intact; changing the slider never rebuilds stations.
            current.multiplier = multiplier
            current.includeMixed = includeMixed
            state:set(current)
        end,
    }
end
