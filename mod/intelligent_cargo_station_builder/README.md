# Intelligent Cargo Station Builder

Target game build: **40444**

A development mod for planning and constructing rail-cargo stations from nearby
industries and towns. It currently provides an in-game cargo construction entry,
but remains an early prototype that requires in-game validation.

Required mods: Advanced Station Builder (revision 4 or newer) and
gabri_cargo_catchment_1 (revision 39 or newer).

## Current analysis and planning core

- Searches nearby INDUSTRY and TOWN components through the engine octree.
- Filters results by the exact configured radius using bounding-volume centers.
- Reads industry input/output cargo types from StockList stocks and production
  rules.
- Collects maximum yearly consumption/production values where the engine
  utility provides them.
- Reads town cargo needs separately for each district.
- Resolves each `CargoClassId` through `api.res.cargoClassRep` and uses the
  resource's `tag` to map known classes to Liquid, Bulk, Flatbed, and Goods.
- Counts one terminal per facility and required specialization; multiple cargo
  types of the same specialization at one facility count as one terminal.
- Reports unknown/custom cargo classes instead of silently assigning them to a
  potentially incorrect platform type.
- Allocates required terminals to platform slots in a stable specialization
  order and reports overflow instead of silently dropping demand.
- Builds cargo platform module names per platform while reusing the Advanced
  Station Builder's existing layout geometry.

## Calling the planner

    local planner = require "intelligent_cargo_station_builder::/stations/intelligent_cargo_station_builder/planner.lua"
    local result = planner.plan({ x = worldX, y = worldY }, searchRadius)

For a combined cargo and station-layout plan:

    local stationPlan = require "intelligent_cargo_station_builder::/stations/intelligent_cargo_station_builder/station_plan.lua"
    local result = stationPlan.build(
        { x = worldX, y = worldY },
        searchRadius,
        constructionParams,
        "cargo",
        availablePlatformCount
    )

The optional `availablePlatformCount` argument can impose a stricter limit
when the caller knows about an external restriction. When omitted, the planner
counts the cargo-platform rows in the actual ASB layout generated from the
current construction settings. It never assumes a fixed vanilla limit. The
result includes the analysis, ASB layout, per-platform specialization
assignments, generated module table, and capacity diagnostics.

## Construction descriptor helper

`station_template.lua` turns a completed station plan into the game's
`{ constructions = ... }` descriptor. It copies every incoming construction
parameter, adds the ASB snap-protection marker, and adds ASB's separate cargo
tracks construction when the layout contains passthrough tracks or a throat.
The actual track edges, throat and signals remain delegated to ASB's
`cargoTracksFn`; this helper does not duplicate that geometry.

## In-game construction entry

The `cargo_station.metacon.tl` entry reuses the Advanced Station Builder cargo
menu definition and routes its template callback to this mod. The menu defaults to 320 m (eight 40 m sections) and exposes a cargo-range
slider using the compatible `maranggCargoRangeMultiplier` parameter
(0.25x–10x, default 2x). Building controls are intentionally hidden:
construction always uses a centered large main building with its matching
cargo side buildings.

The callback reads the current terrain cursor through
`api.gui.mouse.hasTerrainPosition()` and `getTerrainPosition()`. It uses a
200 m planning baseline multiplied by the selected range value, then runs the
planner and creates the station template. The baseline must be checked against
the actual station catchment in-game. If no valid
terrain position is available, it falls back to a normal, unplanned ASB cargo
layout rather than inventing coordinates.

The generated station keeps all incoming construction parameters. The ASB
passthrough/throat construction receives the same effective layout parameters,
so its track geometry remains aligned with the large main building. The cargo
tracks construction continues to call ASB's original `cargoTracksFn`.

The large main building is fixed independently of track count and centered
along the platforms. The planner adds the corresponding ASB cargo side-building
modules even though the ASB menu's normal large-building option would otherwise
choose a single building.

## Known limitations

- The resource-tag mapping is structurally based on the 40444 TealDef API, but
  the actual tags used by every vanilla and modded cargo class still need
  in-game validation.
- The planner and construction entry reuse Advanced Station Builder modules
  and track construction; the dependency is declared in mod.json.
- The physical platform count is derived from the ASB layout for the selected
  settings. A separate global limit contributed by unrelated station mods is
  not discovered automatically yet; callers may pass a stricter limit.
- The placement cursor position and callback lifecycle need in-game validation:
  in particular, verify whether the game re-evaluates the template after the
  player moves the cursor. The current callback analyzes the last valid terrain
  position available when it runs.
- The planner currently uses one circular search area centered on the placement
  cursor. It does not yet union the separate catchment circles generated by
  every main/side building.
- The 200 m base radius and the range multiplier are grounded in the 40444
  construction documentation and gabri_cargo_catchment_1 parameter contract,
  but the combined result needs in-game comparison with the visible catchment.
- Existing cargo stations are not yet expandable through this mod.

## Compatibility rules

The mod does not overwrite Advanced Station Builder or Advanced Station Editor
scripts. The construction adapter copies all incoming parameters to both the
station and ASB track constructions, including
`maranggCargoRangeMultiplier` from gabri_cargo_catchment_1 and parameters
belonging to other mods. Only the ASB snap marker and the effective building
settings are changed.
