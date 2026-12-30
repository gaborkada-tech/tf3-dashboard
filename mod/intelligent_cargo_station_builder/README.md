# Intelligent Cargo Station Builder

Target game build: **40444**

This is the first development revision of a separate rail-cargo station builder.
It adds a non-invasive analysis core and intentionally does not replace the
base modular-station scripts.

## Current contents

- Spatial search for INDUSTRY and TOWN components using the engine octree.
- Exact radius filtering using entity bounding-volume centers.
- Industry input/output cargo IDs from StockList stocks, supplemented by
  UtilStock.getInputsOutputsFromRules.
- Town cargo demand IDs from residential, commercial and industrial district
  needs.
- Facility-level results, so multiple cargo types at one facility can later be
  grouped into one terminal per required platform specialization.

## Important status

Revision 1 is an **analysis-core prototype**, not yet the complete in-game
station-building workflow. It does not yet expose a construction-menu entry,
derive cargo-class-to-platform specialization mappings, calculate a modded
platform limit, or generate/replace station modules. Those parts must be added
before this can be called a finished usable builder.

The module is designed to preserve compatibility: it does not overwrite the
Advanced Station Builder or Editor scripts, and it does not replace existing
construction parameter tables. Future construction updates must retain
maranggCargoRangeMultiplier and every other existing parameter.

## Calling the analyzer

    local planner = require "intelligent_cargo_station_builder::/stations/intelligent_cargo_station_builder/planner.lua"
    local result = planner.analyze({ x = worldX, y = worldY }, searchRadius)

The result contains industries, towns, and counts. Each industry record has
inputs and outputs cargo ID arrays; each town record has a needs array of cargo
IDs.
