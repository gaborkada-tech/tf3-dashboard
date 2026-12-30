# Intelligent Cargo Station Builder

Target game build: **40444**

A separate development mod for planning rail-cargo station capacity from nearby
industries and towns. This is still a development prototype, not a finished
in-game construction tool.

## Current analysis core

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

## Calling the planner

    local planner = require "intelligent_cargo_station_builder::/stations/intelligent_cargo_station_builder/planner.lua"
    local result = planner.plan({ x = worldX, y = worldY }, searchRadius)

The result contains the discovered facilities and `terminalPlan`, including
facility-level terminal requirements, totals by specialization, and unresolved
cargo classes.

## Known limitations

- The resource-tag mapping is structurally based on the 40444 TealDef API, but
  the actual tags used by every vanilla and modded cargo class still need
  in-game validation.
- Platform limits are not yet discovered dynamically from installed mods.
- There is no construction-menu entry or GUI for choosing the range yet.
- It does not yet generate station modules, side buildings, station tracks, or
  passthrough tracks.
- Existing cargo stations are not yet expandable through this mod.

## Compatibility rules

The mod does not overwrite Advanced Station Builder or Advanced Station Editor
scripts. When construction integration is added, all existing construction
parameters must be copied forward, including
`maranggCargoRangeMultiplier` from gabri_cargo_catchment_1 and parameters
belonging to other mods. Only explicitly changed keys should be replaced.
