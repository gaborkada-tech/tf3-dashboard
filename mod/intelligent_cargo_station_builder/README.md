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

The caller must supply `availablePlatformCount` from the active station layout;
there is deliberately no hard-coded vanilla platform limit. The result includes
the analysis, ASB layout, per-platform specialization assignments, generated
module table, and capacity diagnostics.

## Known limitations

- The resource-tag mapping is structurally based on the 40444 TealDef API, but
  the actual tags used by every vanilla and modded cargo class still need
  in-game validation.
- The combined planner currently reuses the Advanced Station Builder layout
  module and therefore expects that mod to be installed. It does not yet invoke
  the ASB construction template or generate its passthrough/throat track
  construction.
- The maximum platform count must currently be supplied by the caller; dynamic
  discovery from installed station mods is not implemented yet.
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
