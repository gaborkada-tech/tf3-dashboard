-- TF3 Line Alternatives Cleanup
-- One-shot: clears only Stop.alternativeTerminals on player-owned lines.
-- Primary terminal, stop order, waypoints, filters and all other fields are preserved.

local MOD_ID = "tf3_line_alternatives_cleanup"
local BATCH_SIZE = 4

local function newState()
    return {
        phase = "waiting",
        done = false,
        index = 1,
        total = 0,
        linesChanged = 0,
        stopsChanged = 0,
        alternativesRemoved = 0,
        failedLines = 0,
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

    if s.done then
        return
    end

    -- Parameter values are 1-based: 1 = Do nothing, 2 = Remove all alternatives.
    local ownParams = getOwnParams()
    if ownParams.runCleanup ~= 2 then
        state:set(s)
        return
    end

    if not s.entities then
        s.entities = api.engine.getEntitiesWithComponent(
            api.type.ComponentType.LINE,
            {
                requireOwnedByPlayer = api.engine.util.getPlayer(),
            }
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
            -- The constructor makes an independent copy of the complete line component.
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
                -- Engine-state commands execute immediately; callback reports success.
                api.cmd.sendCommand(
                    api.cmd.makeLineUpdateCmd(entity, lineData),
                    function(_commandData, success, _resultEntities)
                        if success then
                            s.linesChanged = s.linesChanged + 1
                            s.stopsChanged = s.stopsChanged + changedStopsForLine
                            s.alternativesRemoved = s.alternativesRemoved + removedForLine
                        else
                            s.failedLines = s.failedLines + 1
                            print(string.format(
                                "[TF3 Line Alternatives Cleanup] ERROR updating line entity %s",
                                tostring(entity)
                            ))
                        end
                    end
                )
            end
        end
    end

    if s.index > s.total then
        s.done = true
        s.phase = "done"
        print(string.format(
            "[TF3 Line Alternatives Cleanup] Finished. Lines scanned: %d; lines changed: %d; stops changed: %d; alternatives removed: %d; failed line updates: %d",
            s.total,
            s.linesChanged,
            s.stopsChanged,
            s.alternativesRemoved,
            s.failedLines
        ))
    end

    state:set(s)
end

return {
    update = update,
}
