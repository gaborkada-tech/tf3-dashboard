-- TF3 Line Alternatives Cleanup
-- One-shot: clears only Stop.alternativeTerminals on player-owned lines.
-- Primary terminal, stop order, waypoints, filters and all other fields are preserved.

local MOD_ID = "tf3_line_alternatives_cleanup"
local BATCH_SIZE = 4

local function newState()
    return {
        phase = "waiting",
        runVersion = 2,
        done = false,
        index = 1,
        total = 0,
        linesChanged = 0,
        stopsChanged = 0,
        alternativesRemoved = 0,
        failedLines = 0,
        pendingCommands = 0,
    }
end

local function getOwnParams()
    local allParams = api.engine.config.getModParams() or {}
    return allParams[MOD_ID] or {}
end

local function update(_userParams, state, _dt)
    local s = state:get()
    if not s then
        s = newState()
    end

    -- Start a fresh verification run when upgrading from the earlier
    -- counter-only version, whose "done" flag did not verify command results.
    if s.runVersion ~= 2 then
        s.phase = "waiting"
        s.runVersion = 2
        s.done = false
        s.index = 1
        s.total = 0
        s.entities = nil
        s.linesChanged = 0
        s.stopsChanged = 0
        s.alternativesRemoved = 0
        s.failedLines = 0
        s.pendingCommands = 0
    end

    -- Migrate state saved by earlier mod versions and recover missing counters.
    s.phase = s.phase or "waiting"
    if s.done == nil then s.done = false end
    s.index = s.index or 1
    s.total = s.total or 0
    s.linesChanged = s.linesChanged or 0
    s.stopsChanged = s.stopsChanged or 0
    s.alternativesRemoved = s.alternativesRemoved or 0
    s.failedLines = s.failedLines or 0
    s.pendingCommands = s.pendingCommands or 0

    if s.done then
        state:set(s)
        return
    end

    -- Parameter values are 1-based: 1 = Do nothing, 2 = Remove all alternatives.
    local ownParams = getOwnParams()
    if ownParams.runCleanup ~= 2 then
        state:set(s)
        return
    end

    if not s.entities then
        s.entities = api.engine.system.lineSystem.getLinesForPlayer(
            api.engine.util.getPlayer()
        ) or {}

        s.total = #s.entities
        s.index = 1
        s.phase = "running"

        print(string.format(
            "[TF3 Line Alternatives Cleanup] Started. Player-owned lines found: %d",
            s.total
        ))
    end

    local processedThisTick = 0

    while s.index <= s.total and processedThisTick < BATCH_SIZE do
        local entity = s.entities[s.index]
        s.index = s.index + 1
        processedThisTick = processedThisTick + 1

        local originalLine = api.engine.getComponent(entity, api.type.ComponentType.LINE)
        if originalLine and originalLine.stops then
            local lineData = api.type.Line.new(originalLine)
            local removedForLine = 0
            local changedStopsForLine = 0

            for _, stop in ipairs(lineData.stops) do
                local alternatives = stop.alternativeTerminals
                local count = alternatives and #alternatives or 0

                if count > 0 then
                    removedForLine = removedForLine + count
                    changedStopsForLine = changedStopsForLine + 1
                    stop.alternativeTerminals = {}
                end
            end

            if removedForLine > 0 then
                s.pendingCommands = s.pendingCommands + 1
                api.cmd.sendCommand(
                    api.cmd.makeLineUpdateCmd(entity, lineData),
                    function(_commandData, success)
                        -- Count a line only after the engine confirms the command
                        -- and a fresh component read verifies the alternatives are gone.
                        local verifiedRemoved = 0
                        local verifiedStops = 0
                        local verified = false

                        if success then
                            local updatedLine = api.engine.getComponent(
                                entity,
                                api.type.ComponentType.LINE
                            )

                            if updatedLine and updatedLine.stops then
                                local remaining = 0
                                for _, updatedStop in ipairs(updatedLine.stops) do
                                    local alternatives = updatedStop.alternativeTerminals
                                    local count = alternatives and #alternatives or 0
                                    remaining = remaining + count
                                end

                                if remaining == 0 then
                                    verified = true
                                    verifiedRemoved = removedForLine
                                    verifiedStops = changedStopsForLine
                                end
                            end
                        end

                        if verified then
                            s.linesChanged = s.linesChanged + 1
                            s.stopsChanged = s.stopsChanged + verifiedStops
                            s.alternativesRemoved = s.alternativesRemoved + verifiedRemoved
                        else
                            s.failedLines = s.failedLines + 1
                            print(string.format(
                                "[TF3 Line Alternatives Cleanup] Line update failed verification. Entity: %s; command success: %s",
                                tostring(entity),
                                tostring(success)
                            ))
                        end

                        s.pendingCommands = math.max(0, s.pendingCommands - 1)
                        state:set(s)
                    end
                )
            end
        end
    end

    if s.index > s.total and s.pendingCommands == 0 then
        s.done = true
        s.phase = "done"
        print(string.format(
            "[TF3 Line Alternatives Cleanup] Finished. Lines scanned: %d; lines verified changed: %d; stops changed: %d; alternatives removed: %d; failed lines: %d",
            s.total,
            s.linesChanged,
            s.stopsChanged,
            s.alternativesRemoved,
            s.failedLines
        ))
    end

    state:set(s)
end

function data()
    return {
        update = update,
    }
end
