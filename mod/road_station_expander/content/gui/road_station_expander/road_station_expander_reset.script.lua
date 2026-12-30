--[[
  Road Station Expander - what happens to this mod's settings when the
  construction menu is closed. Chosen in the menu with the "Remember Settings"
  button (rse_keep):
    1 = Yes : the last settings are kept
    2 = No  : all rse_ settings return to their defaults (V1.4 behaviour)

  The game converts a construction's script parameters into menu parameters in
  ::/gui/construction/construction_react_util.tl. Menu parameters know
  resetOnMenuClose (used by the game's own Height/Bend parameters), but the
  conversion never sets it for script parameters. This hook wraps the exported
  getConstructionDefinitions and, for this mod's parameters only (keys
  starting with "rse_"):
    - sets resetOnMenuClose on every rse_ setting according to the rse_keep
      button (the menu reads these flags whenever a setting changes or a
      station is chosen, see construction.tl updateResetOnMenuCloseParams),
    - makes rse_keep itself never reset and shared by all station types,
    - shows rse_keep in the bottom-left toolbar (Height / Rotation /
      Underground) and gives it an onChangeFn that flips the flags and lets
      the right-hand panel read them again at once (the toolbar and the panel
      are separate components, each with its own reset list).
  The game's own parameters and other mods' parameters are passed through
  unchanged.
]]

local MOD_ID = "road_station_expander"
local KEEP_KEY = "rse_keep"
local REMEMBER = 1
local debugLog = false

local function log(...)
  if debugLog then print("[" .. MOD_ID .. "]", ...) end
end

-- Every setting this mod adds starts with "rse_"
local function isModParam(key)
  return type(key) == "string" and key:find("^rse_") ~= nil
end

-- Current choice and every rse_ menu parameter whose flag follows it.
-- panelApi: the right-hand settings panel (rse_ settings). The button sits in
-- the bottom-left toolbar, which is a separate component with its own reset
-- list, so the panel has to be refreshed separately. Its API is taken from
-- the onChangeFn calls of the rse_ settings.
local state = { remember = false, params = setmetatable({}, { __mode = "k" }), panelApi = nil }

local function applyFlags()
  local reset = not state.remember
  for param in pairs(state.params) do
    param.resetOnMenuClose = reset
  end
end

local function setRemember(remember, source)
  remember = remember == true
  if state.remember ~= remember then
    state.remember = remember
    applyFlags()
    log("keep settings:", remember and "Remember" or "Reset", "(" .. tostring(source) .. ")")
  end
end

local refreshing = false

-- Change a setting to its current value: the menu then reads the reset flags again.
local function touch(paramsApi, key, value)
  local info = paramsApi.getParamByKey(key)
  if not (info and info.index) then return false end
  paramsApi.changeParam(info.index, value ~= nil and value or info.value)
  return true
end

local PANEL_KEYS = { "rse_count", "rse_length", "rse_access", "rse_side" }

local function refreshPanel()
  local panelApi = state.panelApi
  if panelApi == nil then
    log("panel refresh: no panel API yet (takes effect with the next setting change)")
    return
  end
  local ok, result = pcall(function()
    for _, key in ipairs(PANEL_KEYS) do
      if touch(panelApi, key) then return key end
    end
    return nil
  end)
  log("panel refresh:", ok and tostring(result) or ("failed " .. tostring(result)))
end

local function onKeepChange(newValue, paramsApi, oldValue)
  log("button changed:", tostring(oldValue), "->", tostring(newValue), "refreshing:", tostring(refreshing))
  setRemember(newValue == REMEMBER, "button")
  if refreshing then return end
  refreshing = true
  -- The toolbar computed its reset list before calling us (rse_keep itself is
  -- never reset, so only the panel matters).
  refreshPanel()
  refreshing = false
end

-- onChangeFn of every other rse_ setting: remember the panel API.
local function onPanelChange(newValue, paramsApi, oldValue)
  if paramsApi ~= nil and state.panelApi ~= paramsApi then
    state.panelApi = paramsApi
    log("panel API captured")
  end
end

local function prepareKeepParam(param)
  param.resetOnMenuClose = false
  param.preserveValueInAllCategories = true   -- one choice for bus/tram and truck stations
  param.onChangeFn = onKeepChange
  -- Show it in the bottom-left toolbar (Height / Rotation / Underground)
  -- and styled like the game's Underground setting: label on the left, a
  -- two-part button on the right, in the same group (no separator between).
  local okLoc, toolbar = pcall(function() return api.type["enum"].ScriptParamLocation.Toolbar end)
  if okLoc and toolbar ~= nil then param.location = toolbar end
  local okMode, horizontal = pcall(function() return api.type["enum"].ScriptParamDisplayMode.Horizontal end)
  if okMode and horizontal ~= nil then param.displayMode = horizontal end
  param.group = "undergroundMode"
  -- Called with the current values on every menu update: keeps the choice in
  -- sync after a savegame load, when the menu shows the stored value again.
  local check = param.checkEnabledFn
  param.checkEnabledFn = function(values)
    if type(values) == "table" and values[KEEP_KEY] ~= nil then
      setRemember(values[KEEP_KEY] == REMEMBER, "sync rse_keep=" .. tostring(values[KEEP_KEY])
        .. " platforms=" .. tostring(values.platforms) .. " rse_count=" .. tostring(values.rse_count))
    end
    if check then return check(values) end
    return "Enabled"
  end
end

-- ===== Train stations through our hidden template =====
-- The menu writes the construction to build into constructionBuilder
-- (construction_react_util.getActionParams). For the game's train station
-- item (also when another mod changed it) we point the builder at our hidden
-- metacon and pass the settings of our side window; the game's station file
-- and other mods' scripts are not changed. With the Expander set to Off in
-- the window nothing is changed at all.
-- The side window (road_station_expander_window.script) and this hook share
-- one table, kept in the shared construction_react_util module (__rse).
local GAME_RAIL_CON = "stations/rail/modular_station/modular_station.con"
local STOP_ERA_KEY = "rse_stop_era"
local STOP_ERA_STEM = { [2] = "small_old", [3] = "small_mid", [4] = "small_new" }   -- 1 = Auto
local META_NAME = "rse_passenger_station.metacon"
local metaRes = nil
local swapLogged = {}

local function swapLog(key, ...)
  if not swapLogged[key] then
    swapLogged[key] = true
    log(...)
  end
end

local function sharedState(util)
  if type(util.__rse) ~= "table" then
    util.__rse = { S = { on = true, building = 1, pos = 1, rspec = { 1, 1, 1, 1, 1 } }, rail = nil, railSeq = 0 }
  end
  return util.__rse
end

local function findMetaRes()
  if metaRes ~= nil then return metaRes or nil end
  metaRes = false
  local ok, err = pcall(function()
    for id, name in pairs(api.res.metaConstructionRep.getAll()) do
      if type(name) == "string" and name:find(META_NAME, 1, true) then metaRes = name end
    end
  end)
  swapLog("meta", "hidden template res:", tostring(metaRes), ok and "" or tostring(err))
  return metaRes or nil
end

local function isRailStation(definition)
  local c = type(definition) == "table" and definition.constructions
  local first = type(c) == "table" and c[1]
  return type(first) == "string" and first:find(GAME_RAIL_CON, 1, true) ~= nil
end

-- what the window shows: kind of the chosen train station and its track count
local function setRail(R, rail)
  local old = R.rail
  local same = (old == nil and rail == nil) or (old ~= nil and rail ~= nil
    and old.template == rail.template and old.tracks == rail.tracks)
  if not same then
    R.rail = rail
    R.railSeq = (R.railSeq or 0) + 1
  end
end

-- ===== Controller (gamepad mode, e.g. PS5 / Xbox) =====
-- With a controller our side window must never take the focus by itself (it
-- would keep the controls). Like the game's own settings panel (LB+Y), the
-- player enters it with a button of the construction tool: we add one input
-- action to the tool's list (the game adds its own the same way in
-- getActionParams: inputActions / inputActionPrompts / inputActionsHandler),
-- shown with its button in the controls list. The window gives the focus back
-- with Back (see road_station_expander_window.script).
-- X (IA_OPTION1) is free while building stations and stops (user tested). Where X
-- already does something (station editor: X picks the module bulldozer; tools with
-- a build mode use X) we take "hold X" instead, so one press never does two things.
local PAD_ACTION = "IA_OPTION1"
local PAD_ACTION_HOLD = "IA_OPTION1_LONG"
local X_ACTIONS = { "IA_OPTION1", "IA_OPTION1_LONG", "IA_CHANGE_BUILD_MODE", "IA_CONSTRUCTION_CYCLE_NEXT", "IA_INSPECTOR", "selectModuleBulldozer" }
local PAD_PROMPT = "Station Expander"

local function isOurStationEntity(entity)
  if type(entity) ~= "number" or entity < 0 then return false end
  local found = false
  pcall(function()
    local c = api.engine.getComponent(entity, api.type.ComponentType.CONSTRUCTION)
    local f = c and tostring(c.fileName) or ""
    found = f:find(GAME_RAIL_CON, 1, true) ~= nil or f:find("stations/street/modular_street_station/", 1, true) ~= nil
  end)
  return found
end

local function addPadAction(R, result, editing)
  local ap = result and result.constructionActionParams
  if type(ap) ~= "table" then return end
  local names, prompts, active = {}, {}, {}
  for k, v in pairs(ap.inputActions or {}) do names[k] = v end
  for k, v in pairs(ap.inputActionPrompts or {}) do prompts[k] = v end
  for k, v in pairs(ap.inputActionActive or {}) do active[k] = v end
  local action = PAD_ACTION
  if editing then action = PAD_ACTION_HOLD end
  for _, ia in ipairs(X_ACTIONS) do
    if names[ia] ~= nil then action = PAD_ACTION_HOLD end
  end
  if names[action] ~= nil then
    swapLog("padbusy", "controller button already used by the game here:", action)
    return
  end
  names[action] = "rse_station_window"
  prompts[action] = PAD_PROMPT
  R.pad = R.pad or {}
  R.pad.action = action
  ap.inputActions = names
  ap.inputActionPrompts = prompts
  ap.inputActionActive = active
  local theirs = ap.inputActionsHandler
  ap.inputActionsHandler = function(actionId)
    if actionId == action then
      R.pad = R.pad or {}
      if R.pad.focus then return end   -- one press can call this more than once
      R.pad.enteredAt = os.clock()
      R.pad.focus = true
      R.pad.want = true
      R.pad.seq = (R.pad.seq or 0) + 1
      log("controller: enter side window")
      return
    end
    if theirs then return theirs(actionId) end
  end
  swapLog("pad" .. action, "controller button added:", action)
end

local function installSwap(util)
  if type(util.getActionParams) ~= "function" then
    print("[road_station_expander] getActionParams not found: swap not installed")
    return
  end
  local R = sharedState(util)
  local getActionParams = util.getActionParams
  util.getActionParams = function(definition, params, repository, isGamepadMode, refParams, entity, ...)
    local result = getActionParams(definition, params, repository, isGamepadMode, refParams, entity, ...)
    local okPad, errPad = pcall(function()
      if isGamepadMode ~= true then return end
      local resName = type(definition) == "table" and definition.resName
      local ours = isRailStation(definition) or isOurStationEntity(entity)
      if ours then addPadAction(R, result, isOurStationEntity(entity)) end
    end)
    if not okPad then swapLog("paderr", "controller button failed:", tostring(errPad)) end
    local ok, err = pcall(function()
      -- roadside stops: Building Era from the toolbar setting (rse_stop_era, added in
      -- mod.script): build the game's stop of that era instead of the chosen one.
      -- Stops are edge objects: action ACTION_STREET_TERMINAL_BUILDER, edgeObjectBuilder.
      local resName = type(definition) == "table" and definition.resName
      if type(resName) == "string" and resName:find("small_stops/small_", 1, true) then
        setRail(R, nil)   -- no side window for stops
        local eb = result and result.constructionActionParams and result.constructionActionParams.edgeObjectBuilder
        if not eb then return end
        local era = 1
        pcall(function() era = tonumber(eb.params[STOP_ERA_KEY]) or 1 end)
        local stem = STOP_ERA_STEM[era]
        if not stem then return end
        local name = tostring(eb.resName)
        local newName = name:gsub("small_stops/small_%a+", "small_stops/" .. stem, 1)
        if newName ~= name then
          eb.resName = newName
          swapLog("stop" .. newName, "stop builder era", era, name, "->", newName)
        end
        return
      end
      if not isRailStation(definition) then
        if type(definition) == "table" then setRail(R, nil) end
        return
      end
      local template = definition.constructionTemplate or -1
      if template < 0 or template >= 12 then setRail(R, nil); return end
      local cb = result and result.constructionActionParams and result.constructionActionParams.constructionBuilder
      if not cb then return end
      local p = {}
      for k, v in pairs(cb.params or {}) do p[k] = v end
      local tracks = type(p.tracks) == "number" and p.tracks or 1
      setRail(R, { template = template, tracks = tracks, cargo = template >= 6, head = template % 2 == 1 })
      local S = R.S
      if not S.on then return end
      local res = findMetaRes()
      if not res then return end
      p.rse_templateIndex = template
      -- length of another mod (BIGGER TRAINSTATIONS: 40 m steps)
      local btLength = p.bigger_trainstations_length
      if type(btLength) == "number" then p.rse_modules = btLength end
      -- longer than the game's 320 m (side window): 40 m modules, up to the game's grid (21)
      local LENGTH_MODULES = { nil, 10, 12, 14, 16, 18, 21 }
      local own = LENGTH_MODULES[S.length or 1]
      if own then p.rse_modules = own end
      p.rse_main_building = S.building or 1
      p.rse_era = S.era or 1
      p.rse_building_pos = (template % 2 == 1) and 1 or (S.pos or 1)
      for i = 1, 5 do p["rse_rspec_" .. i] = (S.rspec and S.rspec[i]) or 1 end
      cb.constructions = { res }
      cb.constructionTemplate = -1
      cb.params = p
      swapLog("swap" .. template, "builder uses hidden template for train station template", template,
        "tracks", tostring(p.tracks), "length", tostring(p.length), "bt length", tostring(btLength))
    end)
    if not ok then swapLog("err", "swap failed:", tostring(err)) end
    return result
  end
  log("train station swap installed")
end

-- ===== Station editor: modules of the station's own era =====
-- The construction menu builds its module list once from
-- construction_react_util.getModuleDefinitions() and checks each module's
-- availability against the current year on every step. We keep the
-- availability tables of our stations' modules (road stations, modular train
-- station) so the side-window watcher can show, while a station is edited, the
-- modules of the year that station was built for (original values otherwise).
local MODULE_DIRS = { "stations/rail/modular_station/", "stations/street/modular_street_station/" }

local function isStationModule(resName)
  if type(resName) ~= "string" then return false end
  for _, dir in ipairs(MODULE_DIRS) do
    if resName:find(dir, 1, true) then return true end
  end
  return false
end

local function installModuleEra(util)
  if type(util.getModuleDefinitions) ~= "function" then
    print("[road_station_expander] getModuleDefinitions not found: station editor era not installed")
    return
  end
  local R = sharedState(util)
  local getModuleDefinitions = util.getModuleDefinitions
  util.getModuleDefinitions = function(...)
    local defs = getModuleDefinitions(...)
    local ok, err = pcall(function()
      local list = {}
      for _, d in ipairs(defs or {}) do
        local a = type(d) == "table" and d.availability
        if type(a) == "table" and isStationModule(d.resName) then
          list[#list + 1] = { av = a, from = a.yearFrom or 0, to = a.yearTo or 0, name = d.resName }
        end
      end
      R.eraModules = list
      log("station modules for the editor:", #list)
    end)
    if not ok then print("[road_station_expander] station editor era failed:", tostring(err)) end
    return defs
  end
end

local function hook(_replacementApi)
  local ok, util = pcall(ug_require, "::/gui/construction/construction_react_util.tl")
  if not ok or type(util) ~= "table" or type(util.getConstructionDefinitions) ~= "function" then
    print("[road_station_expander] reset hook not installed: construction_react_util not available")
    return
  end
  installSwap(util)
  installModuleEra(util)
  local getDefinitions = util.getConstructionDefinitions
  util.getConstructionDefinitions = function(...)
    local definitions = getDefinitions(...)
    if type(definitions) == "table" then
      local count = 0
      for _, definition in ipairs(definitions) do
        local params = type(definition) == "table" and definition.params
        if type(params) == "table" then
          for _, param in ipairs(params) do
            if type(param) == "table" and isModParam(param.key) then
              if param.key == KEEP_KEY then
                prepareKeepParam(param)
              elseif param.key == STOP_ERA_KEY then
                -- stops: the era stays chosen like the game's own toolbar settings,
                -- also when the player switches between stop types
                param.resetOnMenuClose = false
                param.preserveValueInAllCategories = true
              else
                state.params[param] = true
                param.resetOnMenuClose = not state.remember
                local own = param.onChangeFn
                param.onChangeFn = function(newValue, paramsApi, oldValue)
                  onPanelChange(newValue, paramsApi, oldValue)
                  if own then return own(newValue, paramsApi, oldValue) end
                end
                count = count + 1
              end
            end
          end
        end
      end
      if count > 0 then log("definitions prepared, rse_ settings:", count) end
    end
    return definitions
  end
end

function data()
  return { hook = hook }
end
