-- Temporary test hook for the GUI -> GameScriptWithGui event path.
log.message("Intelligent Cargo Station Builder: preview test script loaded.")
-- Wraps ASE selector hover callbacks without changing their original behavior.

-- The terrain cursor belongs to the main world-view GUI component.
local EVENT_ID = "mainView"
local EVENT_NAME = "intelligentCargoStationBuilder.previewPosition"
local installed = false
local sent = false

local function cursorPosition()
    if api.gui == nil or api.gui.mouse == nil then
        return nil, "api.gui.mouse unavailable"
    end
    if not api.gui.mouse.hasTerrainPosition() then
        return nil, "terrain position unavailable"
    end
    local p = api.gui.mouse.getTerrainPosition()
    if p == nil then
        return nil, "terrain position is nil"
    end
    return { x = p.x, y = p.y, z = p.z }, nil
end

local function hook(_replacementApi : ReactReplacementApi)
    if installed then return end

    local ok, util = pcall(function()
        return ug_require "::/gui/construction/construction_react_util.tl" as {string : any}
    end)
    if not ok or type(util) ~= "table" then
        log.message("Intelligent Cargo Station Builder: preview test could not load construction_react_util")
        return
    end

    local register = util.RegisterCustomSelectorBasedActionRecipe
    if type(register) ~= "function" then
        log.message("Intelligent Cargo Station Builder: preview test could not find RegisterCustomSelectorBasedActionRecipe")
        return
    end

    util.RegisterCustomSelectorBasedActionRecipe = function(recipeName : string, selector : any, ... : any) : any
        if type(recipeName) == "string" and string.find(recipeName, "Ase", 1, true) == 1
                and type(selector) == "table" and type(selector.onHover) == "function" then
            local originalOnHover = selector.onHover
            selector.onHover = function(p : any, entity : any, ... : any) : any
                log.message("Intelligent Cargo Station Builder: preview test onHover invoked; recipe=" .. tostring(recipeName))
                if not sent then
                    sent = true
                    local position, reason = cursorPosition()
                    local payload = {
                        available = position ~= nil,
                        reason = reason,
                        position = position,
                        recipe = recipeName,
                    }
                    local fired, result = pcall(function()
                        return api.gui.fireGuiScriptEvent(EVENT_ID, EVENT_NAME, payload)
                    end)
                    log.message("Intelligent Cargo Station Builder: preview test event send; recipe="
                        .. tostring(recipeName) .. "; id=" .. EVENT_ID
                        .. "; fired=" .. tostring(fired) .. "; result=" .. tostring(result))
                end
                return originalOnHover(p, entity, ...)
            end
        end
        return register(recipeName, selector, ...)
    end

    installed = true
    log.message("Intelligent Cargo Station Builder: preview GUI test hook installed.")
end

return { hook = hook }
