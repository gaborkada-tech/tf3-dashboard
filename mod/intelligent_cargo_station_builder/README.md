# Intelligent Cargo Station Builder

Target game build: **40444**

A separate development mod for planning rail-cargo station capacity from nearby
industries and towns. This is still a development prototype, not a finished
in-game construction tool.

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

The game callback adapter and the custom construction-menu entry are not wired
yet. In particular, the adapter must obtain a reliable world-space center and
range from the game's callback context before it can call `stationPlan.build`.
That callback contract is being verified rather than guessed.

## Known limitations

- The resource-tag mapping is structurally based on the 40444 TealDef API, but
  the actual tags used by every vanilla and modded cargo class still need
  in-game validation.
- The combined planner and construction descriptor helper reuse Advanced
  Station Builder modules and track construction; that mod must be installed.
- The physical platform count is derived from the ASB layout for the selected
  settings. A separate global limit contributed by unrelated station mods is
  not discovered automatically yet; callers may pass a stricter limit.
- There is no construction-menu entry or GUI for choosing the range yet.
- Side-building selection, automatic 320 m / large-building defaults, and
  preservation of all construction parameters have not yet been connected to
  the in-game construction flow.
- Existing cargo stations are not yet expandable through this mod.

## Compatibility rules

The mod does not overwrite Advanced Station Builder or Advanced Station Editor
scripts. When construction integration is added, all existing construction
parameters must be copied forward, including
`maranggCargoRangeMultiplier` from gabri_cargo_catchment_1 and parameters
belonging to other mods. Only explicitly changed keys should be replaced.
