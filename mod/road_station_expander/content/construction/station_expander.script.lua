--[[
  Road Station Expander - construction scripts (bus/tram and truck stations)

  Slot grid (from the game's modular_terminal.script.lua):
    coordI : side row. 0,1,2.. = RIGHT of the access road; -1,-2,.. = LEFT (engine supports +/-10)
    coordJ : length. Each module is 10 m; the game default is 2 modules (0 and 1)
    variant: 0 passenger platform, 1 cargo platform, 3 entrance/exit

  The game's Platforms icons:
    1 = single -> row 0
    2 = double -> rows 0, -1
    3 = quad   -> rows 0, 1, -1, -2
]]

local VARIANT = {
  passengerTerminal = 0,
  cargoTerminal = 1,
  hor_entrance_exit = 3,
  hor_entrance = 4,
  hor_exit = 5,
}

-- Access layouts (rse_access). The game's own access modules on the centre
-- lane: coordJ 0 = front (road side), coordJ 1 = rear end of the station.
--   1 front two-way (game default)
--   2 front two-way + rear two-way
--   3 enter at the front, leave at the rear (one-way through)
--   4 enter at the rear, leave at the front (one-way through)
local ACCESS = {
  [1] = { { 0, "hor_entrance_exit", "entrance_exit.module" } },
  [2] = { { 0, "hor_entrance_exit", "entrance_exit.module" }, { 1, "hor_entrance_exit", "entrance_exit.module" } },
  [3] = { { 0, "hor_entrance", "entrance.module" }, { 1, "hor_exit", "exit.module" } },
  [4] = { { 0, "hor_exit", "exit.module" }, { 1, "hor_entrance", "entrance.module" } },
}

local CARGO_MODULES = {
  [1] = "cargo_platform.module",          -- General
  [2] = "cargo_platform_liquid.module",   -- Liquid
  [3] = "cargo_platform_bulk.module",     -- Bulk
  [4] = "cargo_platform_flatbed.module",  -- Flatbed
  [5] = "cargo_platform_goods.module",    -- Goods
}

-- With an access at the rear end (layouts 2-4) the game's build tool turns the
-- station by 180 degrees while placing it (it then faces the cursor with the
-- rear end). Seen on the map the platforms would jump to the other side and
-- front/rear would swap. For those layouts the layout is built turned by 180
-- degrees as well (rows mirrored, front/rear access swapped), so the result on
-- the map matches the chosen Direction and Entrances/Exits.
local function turnedByTool(access)
  return access ~= nil and access ~= 1
end

local MAX_RIGHT = 9   -- rows 0..9  (game limit 10)
local MAX_LEFT = 10   -- rows -1..-10
local MAX_LENGTH = 10 -- game's maxHeight limit (10 modules = 100 m)

-- identical slot id to the game
local function MangleId(coords)
  return 200000 * (coords[2] + 100) + 100 * (coords[1] + 100) + coords[3]
end

local function clamp(v, lo, hi)
  if v < lo then return lo end
  if v > hi then return hi end
  return v
end

-- Which side rows receive platforms
--   layout        : 1 single, 2 double, 3 quad (the game's Platforms icons)
--   perSide       : Platform Count. Single: on the chosen side. Double/quad: right side.
--   side          : 1 Right, 2 Left (single layout only)
--   leftRequested : Left Side Platforms for double/quad; 0 or nil = same as the right side
local function computeRows(layout, perSideRequested, side, leftRequested)
  local rows = {}
  if layout == 1 then
    local n = math.max(perSideRequested, 1)
    if side == 2 then
      for i = 1, clamp(n, 1, MAX_LEFT) do rows[#rows + 1] = -i end        -- Left
    else
      for i = 0, clamp(n, 1, MAX_RIGHT + 1) - 1 do rows[#rows + 1] = i end -- Right
    end
  else
    local base = (layout >= 3) and 2 or 1
    local nRight = math.max(perSideRequested, base)
    local nLeft = nRight
    if leftRequested and leftRequested > 0 then
      nLeft = math.max(leftRequested, base)
    end
    for i = 0, clamp(nRight, 1, MAX_RIGHT + 1) - 1 do rows[#rows + 1] = i end
    for i = 1, clamp(nLeft, 1, MAX_LEFT) do rows[#rows + 1] = -i end
  end
  return rows
end

local function rowsFromParams(params)
  return computeRows(params.platforms or 1, params.rse_count or 1,
    params.rse_side or 1, params.rse_count_left or 0)
end

-- Per-platform settings are kept per side. Platforms are numbered on each side
-- from the access road outwards: right row 0 = R1, row 1 = R2 ...;
-- left row -1 = L1, row -2 = L2 ... Adding platforms keeps the numbers.
local function sideAndNumber(row)
  if row < 0 then return "l", -row end
  return "r", row + 1
end

-- The side being edited: the Direction side in the single layout, otherwise
-- the "Edited Side" setting (1 Right, 2 Left)
local function editedSide(params)
  if (params.platforms or 1) == 1 then
    return (params.rse_side == 2) and "l" or "r"
  end
  return (params.rse_edit_side == 2) and "l" or "r"
end

local function sideCount(params, s)
  local n = 0
  for _, row in ipairs(rowsFromParams(params)) do
    if (row < 0) == (s == "l") then n = n + 1 end
  end
  return n
end

-- Number of platforms the selector offers (0 = no selector: a single layout
-- with one platform has nothing to edit apart from the general settings)
local function selectorCount(params)
  local n = sideCount(params, editedSide(params))
  if (params.platforms or 1) == 1 and n < 2 then return 0 end
  return n
end

-- The platform chosen in "Edited Platform": side, number (number 0 = All)
local function editedPlatform(params)
  local s = editedSide(params)
  local n = selectorCount(params)
  if n < 1 then return s, 0 end
  local p = (params["rse_edit_" .. n] or 1) - 1
  if p < 1 or p > n then return s, 0 end
  return s, p
end

local function createTemplateFn(captureParams, params)
  local result = {}
  local cargo = (params.templateIndex or 0) >= 3

  local baseSpec = params.specialization or 1
  local function moduleFor(spec)
    if not cargo then return "passenger_platform.module" end
    return CARGO_MODULES[spec] or CARGO_MODULES[1]
  end
  local variant = cargo and VARIANT.cargoTerminal or VARIANT.passengerTerminal

  local layout = params.platforms or 1
  local length = clamp(params.rse_length or 2, 1, MAX_LENGTH)     -- modules (10 m each)
  -- Double/quad: own length for the left side; 0 or nil = same as Platform Length
  local leftLength = length
  local ll = params.rse_length_left or 0
  if layout ~= 1 and ll > 0 then leftLength = clamp(ll, 1, MAX_LENGTH) end

  local access = params.rse_access or 1
  local turned = turnedByTool(access)

  for _, row in ipairs(rowsFromParams(params)) do
    local rowLength = (layout ~= 1 and row < 0) and leftLength or length
    local s, p = sideAndNumber(row)
    local ownLength = params["rse_len_" .. s .. p] or 0        -- 0 = Default
    if ownLength > 0 then rowLength = clamp(ownLength, 1, MAX_LENGTH) end
    local spec = baseSpec
    local ownSpec = params["rse_spec_" .. s .. p] or 1         -- 1 = Default
    if ownSpec > 1 then spec = ownSpec - 1 end
    local module = moduleFor(spec)
    local r = turned and -(row + 1) or row     -- mirror: 0 <-> -1, 1 <-> -2 ...
    for j = 0, rowLength - 1 do
      result[MangleId({ r, j, variant })] = module
    end
  end

  -- entrances / exits on the centre lane (front only = the game's default)
  for _, a in ipairs(ACCESS[access] or ACCESS[1]) do
    local j = a[1]
    if turned then j = 1 - j end               -- front <-> rear
    result[MangleId({ 55, j, VARIANT[a[2]] })] = a[3]
  end

  return result
end

-- Direction only matters for the single layout; greyed out for double and quad
local function checkSideFn(scriptRefParams, params)
  if (params.platforms or 1) ~= 1 then return "Disabled" end
  return "Enabled"
end

-- Left side count only matters for double and quad; greyed out for single
local function checkLeftFn(scriptRefParams, params)
  if (params.platforms or 1) == 1 then return "Disabled" end
  return "Enabled"
end

-- The game calls these as fn(scriptRefParams, params)

-- Edited Side: only for double and quad (single: the Direction side)
local function checkEditSideFn(scriptRefParams, params)
  if (params.platforms or 1) ~= 1 then return "Enabled" end
  return "InputActionOnly"
end

-- Only the selector for the platform count of the edited side is shown.
-- Rows not shown use "InputActionOnly", not "Hidden": hidden parameters are
-- inactive and the game then stops passing parameter values to the scripts.
local function checkEditFn(scriptRefParams, params)
  local size = scriptRefParams and scriptRefParams.size or 0
  if size > 0 and selectorCount(params) == size then return "Enabled" end
  return "InputActionOnly"
end

-- Own type / length rows: only for the platform chosen in the selector
local function checkPlatformFn(scriptRefParams, params)
  local p = scriptRefParams and scriptRefParams.p or 0
  local side = scriptRefParams and scriptRefParams.side
  local s, e = editedPlatform(params)
  if p > 0 and e == p and s == side then return "Enabled" end
  return "InputActionOnly"
end

function data()
  return {
    createTemplateFn = createTemplateFn,
    checkSideFn = checkSideFn,
    checkLeftFn = checkLeftFn,
    checkEditSideFn = checkEditSideFn,
    checkEditFn = checkEditFn,
    checkPlatformFn = checkPlatformFn,
    _computeRows = computeRows,
    _MangleId = MangleId,
  }
end
