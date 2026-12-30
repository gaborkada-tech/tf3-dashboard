-- Temporary receiver for the GUI-side preview-position diagnostic event.
local EVENT_NAME = "intelligentCargoStationBuilder.previewPosition"

return {
    guiHandleEvent = function(_userParams, _state, _guiState, src, id, name, param)
        if name ~= EVENT_NAME then
            return nil
        end

        local position = type(param) == "table" and param.position or nil
        local coordinates = "unavailable"
        if type(position) == "table" then
            coordinates = string.format("(%.3f, %.3f, %.3f)",
                tonumber(position.x) or 0,
                tonumber(position.y) or 0,
                tonumber(position.z) or 0)
        end

        log.message("Intelligent Cargo Station Builder: preview test event RECEIVED; src="
            .. tostring(src) .. "; id=" .. tostring(id)
            .. "; available=" .. tostring(type(param) == "table" and param.available == true)
            .. "; position=" .. coordinates
            .. "; reason=" .. tostring(type(param) == "table" and param.reason or nil)
            .. "; recipe=" .. tostring(type(param) == "table" and param.recipe or nil))
        return nil
    end,
}
