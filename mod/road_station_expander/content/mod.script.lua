--[[
  Road&Rail Station Expander - mod entry point (run script)

  Bus/tram and truck stations (stations/street/modular_street_station/modular_terminal.con):
    - adds Direction / Platform Count / Platform Length / Entrances / per-platform
      settings / Building Era to every station template,
    - replaces createTemplateScript with our own function, which places the game's
      own platform modules in the requested number,
    - Building Era: the game's update function is wrapped (loadScript modifier).
  Train stations (stations/rail/modular_station/modular_station.con): built
  through our hidden template (rse_passenger_station.metacon, chosen by the GUI
  hook and the side window); here only the game's update function is wrapped, so a station
  built in another era keeps it on later edits.
  Roadside stops (stations/street/small_stops): a Building Era setting in the game's
  small settings bar (Toolbar, next to Underground); the GUI hook then builds the
  game's stop of that era (small_old / small_mid / small_new), so no stop script is
  changed and other stop mods keep working. Stops built with V1.9 - V1.9.2 still
  carry rse_era: for them the update function stays wrapped.
  Everything is only changed while it is still the game's own; geometry, roads,
  terminals and costs come from the game's own code.
]]

local MOD_ID = "road_station_expander"
local SCRIPT_REF = MOD_ID .. "::/construction/station_expander.script"

local debugLog = false
local function log(...)
  if debugLog then print("[" .. MOD_ID .. "]", ...) end
end

local function findParam(params, key)
  for _, p in ipairs(params or {}) do
    if p.key == key then return p end
  end
  return nil
end

-- Every template with a "platforms" parameter is a station template.
local function isStationTemplate(tpl)
  local params = tpl.data and tpl.data.params
  return findParam(params, "platforms") ~= nil
end

local function makeParams()
  return {
    {
      key = "rse_side",
      name = _("RSE_SIDE_NAME"),
      tooltip = _("RSE_SIDE_TOOLTIP"),
      uiType = "Button",
      displayMode = "Sparse",   -- name above the buttons, buttons may wrap
      -- Left button first, Right second (as on the map); the values stay 1 = Right, 2 = Left
      values = { _("RSE_SIDE_LEFT"), _("RSE_SIDE_RIGHT") },
      numbers = { 2, 1 },
      defaultIndex = 2,   -- Right, the game's default side
      checkEnabledScript = {
        fileName = SCRIPT_REF .. "@checkSideFn",
        params = {},
      },
    },
    {
      -- Entrances / exits: front only (game default), front + rear, or a
      -- one-way flow through the station. Uses the game's own access modules.
      key = "rse_access",
      group = "rse-access",   -- style class for the 2 x 2 button grid (road_station_expander.css.lua)
      name = _("RSE_ACCESS_NAME"),
      tooltip = _("RSE_ACCESS_TOOLTIP"),
      uiType = "Button",
      displayMode = "Sparse",   -- name above the buttons, buttons may wrap
      values = { _("RSE_ACCESS_FRONT"), _("RSE_ACCESS_BOTH"), _("RSE_ACCESS_FWD"), _("RSE_ACCESS_BWD") },
      tooltips = { _("RSE_ACCESS_FRONT_TT"), _("RSE_ACCESS_BOTH_TT"), _("RSE_ACCESS_FWD_TT"), _("RSE_ACCESS_BWD_TT") },
      defaultIndex = 1,
    },
    {
      key = "rse_count",
      name = _("RSE_COUNT_NAME"),
      tooltip = _("RSE_COUNT_TOOLTIP"),
      uiType = "Button",
      displayMode = "Sparse",   -- name above the buttons, buttons may wrap
      values = { "1", "2", "3", "4", "5", "6", "7", "8", "9", "10" },
      defaultIndex = 1,
    },
    {
      key = "rse_length",
      name = _("RSE_LENGTH_NAME"),
      tooltip = _("RSE_LENGTH_TOOLTIP"),
      uiType = "Button",
      displayMode = "Sparse",   -- name above the buttons, buttons may wrap
      values = { "20 m", "30 m", "40 m", "60 m", "80 m", "100 m" },
      numbers = { 2, 3, 4, 6, 8, 10 },
      defaultIndex = 1,
    },
    {
      -- Double/quad: platforms on the left side; Platform Count then counts the
      -- right side. Stations saved with the old "Same" value (0) still get the
      -- right side's count (see station_expander.script.lua).
      key = "rse_count_left",
      name = _("RSE_LEFT_NAME"),
      tooltip = _("RSE_LEFT_TOOLTIP"),
      uiType = "Button",
      displayMode = "Sparse",   -- name above the buttons, buttons may wrap
      values = { "1", "2", "3", "4", "5", "6", "7", "8", "9", "10" },
      numbers = { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10 },
      defaultIndex = 1,
      checkEnabledScript = {
        fileName = SCRIPT_REF .. "@checkLeftFn",
        params = {},
      },
    },
    {
      -- Double/quad: length of the left side platforms; Platform Length then sets
      -- the right side. Old "Same" value (0) still means the right side's length.
      key = "rse_length_left",
      name = _("RSE_LENGTH_LEFT_NAME"),
      tooltip = _("RSE_LENGTH_LEFT_TOOLTIP"),
      uiType = "Button",
      displayMode = "Sparse",   -- name above the buttons, buttons may wrap
      values = { "20 m", "30 m", "40 m", "60 m", "80 m", "100 m" },
      numbers = { 2, 3, 4, 6, 8, 10 },
      defaultIndex = 1,
      checkEnabledScript = {
        fileName = SCRIPT_REF .. "@checkLeftFn",
        params = {},
      },
    },
    {
      -- Building era: Auto = the current year (game), or the look of 1900 /
      -- 1950 / 1990. The station is built with that year, which picks the models.
      key = "rse_era",
      name = _("RSE_ERA_NAME"),
      tooltip = _("RSE_ERA_TOOLTIP"),
      uiType = "Button",
      displayMode = "Sparse",
      values = { _("RSE_BUILDING_AUTO"), "1900", "1950", "1990" },
      defaultIndex = 1,
    },
  }
end

-- Per-platform settings ("Edited Platform"), kept per side. On each side the
-- platforms are numbered from the access road outwards (1..10).
--   rse_edit_side   : side being edited (double/quad; single uses Direction).
--   rse_edit_<N>    : platform selector with buttons All, 1..N for a side with
--                     N platforms. Only the one of the current count is shown.
--   rse_spec_<s><p> : own cargo specialization of platform p on side s ("l"/"r";
--                     cargo stations only). 1 = Default (Specialization).
--   rse_len_<s><p>  : own length of platform p on side s. 0 = Default
--                     (Platform Length or Left Side Length).
-- The type/length rows are shown only for the platform chosen in the selector.
-- Rows not shown use "InputActionOnly", not "Hidden": hidden parameters are
-- inactive and the game then stops passing parameter values to the scripts.
local MAX_PER_SIDE = 10

local function numbered(key, n)
  return (string.gsub(_(key), "{n}", tostring(n)))
end

local function makePlatformParams(cargo)
  local params = {
    {
      key = "rse_edit_side",
      name = _("RSE_EDIT_SIDE_NAME"),
      tooltip = _("RSE_EDIT_SIDE_TOOLTIP"),
      uiType = "Button",
      displayMode = "Sparse",
      values = { _("RSE_SIDE_LEFT"), _("RSE_SIDE_RIGHT") },
      numbers = { 2, 1 },
      defaultIndex = 2,
      checkEnabledScript = {
        fileName = SCRIPT_REF .. "@checkEditSideFn",
        params = {},
      },
    },
  }
  for n = 1, MAX_PER_SIDE do
    local values = { _("RSE_EDIT_ALL") }
    for p = 1, n do values[#values + 1] = tostring(p) end
    params[#params + 1] = {
      key = "rse_edit_" .. n,
      name = _("RSE_EDIT_NAME"),
      tooltip = _("RSE_EDIT_TOOLTIP"),
      uiType = "Button",
      displayMode = "Sparse",
      values = values,
      defaultIndex = 1,
      checkEnabledScript = {
        fileName = SCRIPT_REF .. "@checkEditFn",
        params = { size = n },
      },
    }
  end
  for _i, side in ipairs({ "l", "r" }) do
    local prefix = side == "l" and "_L" or "_R"
    for p = 1, MAX_PER_SIDE do
      if cargo then
        params[#params + 1] = {
          key = "rse_spec_" .. side .. p,
          name = numbered("RSE_PSPEC_NAME" .. prefix, p),
          tooltip = _("RSE_PSPEC_TOOLTIP"),
          uiType = "Button",
          displayMode = "Sparse",
          values = { _("RSE_DEFAULT"), _("Universal"), _("Liquid"), _("Bulk"), _("Flatbed"), _("Goods") },
          defaultIndex = 1,
          checkEnabledScript = {
            fileName = SCRIPT_REF .. "@checkPlatformFn",
            params = { p = p, side = side },
          },
        }
      end
      params[#params + 1] = {
        key = "rse_len_" .. side .. p,
        name = numbered("RSE_PLEN_NAME" .. prefix, p),
        tooltip = _("RSE_PLEN_TOOLTIP"),
        uiType = "Button",
        displayMode = "Sparse",
        values = { _("RSE_DEFAULT"), "20 m", "30 m", "40 m", "60 m", "80 m", "100 m" },
        numbers = { 0, 2, 3, 4, 6, 8, 10 },
        defaultIndex = 1,
        checkEnabledScript = {
          fileName = SCRIPT_REF .. "@checkPlatformFn",
          params = { p = p, side = side },
        },
      }
    end
  end
  return params
end

-- "Remember Settings": Yes = keep the settings when the construction menu is
-- closed, No = all rse_ settings return to their defaults (V1.4 behaviour).
-- Shown in the bottom-left toolbar like the game's Underground setting; the GUI
-- hook (gui/road_station_expander/road_station_expander_reset.script.lua)
-- reads it and decides which rse_ settings the menu resets on close.
-- The button itself is always remembered and shared by all station types.
-- Values: 1 = Yes (Remember), 2 = No (Reset). The construction scripts ignore it.
local function makeKeepParam()
  return {
    key = "rse_keep",
    name = _("RSE_KEEP_NAME"),
    tooltip = _("RSE_KEEP_TOOLTIP"),
    uiType = "Button",
    displayMode = "Sparse",   -- the GUI hook shows it like Underground
    values = { _("Yes"), _("No") },   -- the game's own translations
    tooltips = { _("RSE_KEEP_YES_TT"), _("RSE_KEEP_NO_TT") },
    defaultIndex = 2,   -- No: reset, as in V1.4
  }
end

local function isRoadStation(fileName)
  return type(fileName) == "string" and fileName:find("stations/street/modular_street_station/modular_terminal%.con") ~= nil
end

-- Compatibility: another mod may already have replaced a station's template
-- script (often together with its own parameters). Then that station is left
-- alone instead of replacing the other mod's script. A reference starting with
-- "<modId>::" belongs to a mod; the game's own is "/...", "::/..." or relative.
local function isGameScript(ref, scriptName)
  if type(ref) ~= "table" or type(ref.fileName) ~= "string" then return false end
  local f = ref.fileName
  local prefix, path = f:match("^(.-)::(.*)$")
  if prefix and prefix ~= "" then return false end
  path = path or f
  return #path >= #scriptName and path:sub(-#scriptName) == scriptName
end

-- All Stations (mod.io 6421010, modId all_stations_1) wraps the template script
-- of every station that has era templates: its wrapper sets params.year to the
-- era of the chosen template and then calls the original function, stored in
-- params.original. When that original is still the game's, we point it at our
-- function: All Stations keeps doing its job and our settings work too.
local ALL_STATIONS_WRAPPER = "all_stations/template.script@createTemplateFn"
local function isAllStationsWrapper(ref, scriptName)
  if type(ref) ~= "table" or type(ref.fileName) ~= "string" then return false end
  if not ref.fileName:find(ALL_STATIONS_WRAPPER, 1, true) then return false end
  local p = ref.params
  return type(p) == "table" and type(p.original) == "string" and isGameScript({ fileName = p.original }, scriptName)
end

-- ===== Building Era: wrappers around the game's own update functions =====
-- Added with a "loadScript" modifier on the game's script files, so the
-- constructions keep the game's updateScript reference. Other mods that wrap the
-- same functions the same way, or look at the updateScript reference, keep
-- working whatever the mod order is (r60; r45-r59 replaced updateScript, which
-- hid the stations from such mods).
local ERA_YEAR = { [2] = 1900, [3] = 1970, [4] = 2000 }   -- rse_era 2..4 = 1900 / 1950 / 1990
local STOP_MODELS = { [2] = "small_old.mdl", [3] = "small_mid.mdl", [4] = "small_new.mdl" }

local function copyTable(t)
  local c = {}
  for k, v in pairs(t) do c[k] = v end
  return c
end

-- The entrances' street pieces are added by the station's modules, which the
-- game runs after updateFn with its own params (current year): at the end of
-- the build they are switched to the chosen era (old pieces before 1920).
local function fixEntrances(result, year)
  local old = year < 1920
  local hook = result.terminateConstructionHook
  result.terminateConstructionHook = function(...)
    local r
    if hook then r = hook(...) end
    for _, list in ipairs(result.edgeLists or {}) do
      local p = type(list) == "table" and list.params
      if type(p) == "table" and type(p.type) == "string" and p.type:find("/street/constructions/entrance_", 1, true) then
        if old then
          p.type = p.type:gsub("entrance_new", "entrance_old")
        else
          p.type = p.type:gsub("entrance_old", "entrance_new")
        end
      end
    end
    return r
  end
end

-- Bus/tram and truck stations: look from params.year, era chosen with rse_era
local function wrapRoad(script)
  local original = script.updateFn
  script.updateFn = function(captureParams, params, ...)
    local year = type(params) == "table" and ERA_YEAR[params.rse_era or 1]
    if not year then return original(captureParams, params, ...) end
    local p = copyTable(params)
    p.year = year
    local result = original(captureParams, p, ...)
    if type(result) == "table" then fixEntrances(result, year) end
    return result
  end
end

-- Train stations: platform ends from params.year; a station built in another era
-- than the current one keeps that year in rse_year (set by our hidden template)
local function wrapRail(script)
  local original = script.updateFn
  script.updateFn = function(captureParams, params, ...)
    local year = type(params) == "table" and params.rse_year
    if type(year) ~= "number" or year <= 0 then return original(captureParams, params, ...) end
    local p = copyTable(params)
    p.year = year
    return original(captureParams, p, ...)
  end
end

-- Roadside stops built with V1.9 - V1.9.2 (era from the old side window in rse_era):
-- one construction per era, only the model differs. New stops are built as the
-- game's stop of the chosen era instead (see stopModifier and the GUI hook).
local function wrapStop(script)
  local original = script.updateFn
  script.updateFn = function(captureParams, params, ...)
    local model = type(params) == "table" and STOP_MODELS[params.rse_era or 1]
    local id = type(captureParams) == "table" and captureParams.modelId
    if not model or type(id) ~= "string" or not id:find("small_%a+%.mdl$") then
      return original(captureParams, params, ...)
    end
    local c = copyTable(captureParams)
    c.modelId = (id:gsub("small_%a+%.mdl$", model))
    return original(c, params, ...)
  end
end

local function scriptModifier(fileName, script)
  if type(fileName) ~= "string" or type(script) ~= "table" or type(script.updateFn) ~= "function" then
    return script
  end
  local f = fileName:gsub("\\", "/")
  if f:find("::", 1, true) and not f:find("^::") then return script end   -- another mod's file
  if f:find("stations/street/modular_street_station/modular_terminal.script", 1, true) then
    wrapRoad(script)
    log("era wrapper:", fileName)
  elseif f:find("stations/rail/modular_station/modular_station.script", 1, true) then
    wrapRail(script)
    log("era wrapper:", fileName)
  elseif f:find("stations/street/small_stops/small_stops.script", 1, true) then
    wrapStop(script)
    log("era wrapper:", fileName)
  end
  return script
end

local function stationModifier(fileName, data)
  if not isRoadStation(fileName) then return data end
  if type(data) ~= "table" or type(data.constructionTemplates) ~= "table" then return data end
  if not data.createTemplateScript then return data end
  local wrapped = isAllStationsWrapper(data.createTemplateScript, "modular_terminal.script@createTemplateFn")
  if not wrapped and not isGameScript(data.createTemplateScript, "modular_terminal.script@createTemplateFn") then
    print("[" .. MOD_ID .. "] road stations left unchanged: their template script was already replaced ("
      .. tostring(data.createTemplateScript.fileName) .. ")")
    return data
  end
  log("road station template script:", data.createTemplateScript.fileName)

  local touched = 0
  for _, tpl in ipairs(data.constructionTemplates) do
    if isStationTemplate(tpl) then
      local added = false
      -- "Remember Settings" first (shown in the toolbar)
      local all = { makeKeepParam() }
      for _, p in ipairs(makeParams()) do all[#all + 1] = p end
      local cargo = findParam(tpl.data.params, "specialization") ~= nil
      for _, p in ipairs(makePlatformParams(cargo)) do all[#all + 1] = p end
      for _, p in ipairs(all) do
        if not findParam(tpl.data.params, p.key) then
          table.insert(tpl.data.params, p)
          added = true
        end
      end
      if added then touched = touched + 1 end
    end
  end
  if touched == 0 then return data end

  log("patched:", fileName, "station templates:", touched)

  if wrapped then
    -- All Stations ran first: its wrapper stays and calls our function
    data.createTemplateScript.params.original = SCRIPT_REF .. "@createTemplateFn"
    log("road stations: working together with All Stations")
    return data
  end

  -- The original reference is kept for information only; the new function reproduces
  -- the game's behaviour exactly when the mod settings are left at their defaults.
  data.createTemplateScript = {
    fileName = SCRIPT_REF .. "@createTemplateFn",
    params = { rseOrigFileName = data.createTemplateScript.fileName },
  }
  return data
end

-- ===== Roadside stops: Building Era in the toolbar =====
-- The game's six stops: small_old / small_mid / small_new, each also _twosided.
-- Only the game's own files (a "<modId>::" prefix = another mod's construction).
local STOP_ERA_KEY = "rse_stop_era"

local function isGameStop(fileName)
  if type(fileName) ~= "string" then return false end
  local f = fileName:gsub("\\", "/")
  if f:find("::", 1, true) and not f:find("^::") then return false end
  local stem = f:match("small_stops/(small_%a+)[^/]*%.con")
  return stem == "small_old" or stem == "small_mid" or stem == "small_new"
end

local function stopModifier(fileName, data)
  if not isGameStop(fileName) or type(data) ~= "table" then return data end
  data.params = data.params or {}
  if findParam(data.params, STOP_ERA_KEY) then return data end
  table.insert(data.params, {
    key = STOP_ERA_KEY,
    name = _("RSE_ERA_NAME"),
    tooltip = _("RSE_ERA_TOOLTIP"),
    uiType = "Button",
    values = { _("RSE_BUILDING_AUTO"), "1900", "1950", "1990" },
    numbers = { 1, 2, 3, 4 },
    defaultIndex = 1,
    location = "Toolbar",
    postConstructionModifiable = false,
  })
  log("stop era setting added:", fileName)
  return data
end

local function runFn(...)
  addModifier("loadConstruction", stationModifier)
  addModifier("loadConstruction", stopModifier)
  addModifier("loadScript", scriptModifier)
end

function data()
  return {
    runFn = runFn,
  }
end
