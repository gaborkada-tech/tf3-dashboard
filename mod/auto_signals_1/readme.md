# Auto Signals (Transport Fever 3)

Places more signals of the same type along the track, evenly distributed with a configurable minimum spacing.

Inspired by the Transport Fever 2 mod "AutoSig".

Version 1.5

## Usage

The rail signal tools get four extra options:

| Option | Values | Default |
|---|---|---|
| Auto signals | Off, On | Off |
| Minimum spacing | 100 – 2000 m (50 m steps) | 350 m |
| Replace existing | No, Yes | No |
| Direction | Forward, Backward | Forward |

- **Off**: the signal tool works as usual.
- **On**: after placing a signal, signals of the same type (normal or one-way) are
  distributed evenly in the signal's direction, up to the next signal, switch, station
  or track end. The configured value is the minimum spacing; actual spacing may be larger
  to make the intervals equal.
- **Direction = Backward**: the placed signal is the last one; the signals are placed behind
  it, against the direction of travel (e.g. to fill the line up to a station entry signal).
- **Replace existing = Yes**: does not stop at signals of the same direction but removes them
  and spaces the whole section evenly, up to the next switch or station. Signals for the
  opposite direction stay.

The tool remembers the chosen options for all signal types until the game is closed.

If a train is on one of the affected track pieces, the game may refuse to build the signals.
Just place the signal again once the track is clear.

## How it works

- TPF3 signals are edge object constructions (`.con` with an `edgeObject` block). A
  `loadConstruction` modifier adds the four params to every rail signal construction; the
  chosen values end up in the built signal's `EDGE_OBJECT` params.
- The game script `content/auto_signals/auto_signals.script.lua` listens to
  `onPostBuildProposal`, picks up newly built signals with "Auto signals" on and queues a job.
- `guiUpdate` runs the job: walks the track, then rebuilds the passed edges with the new
  signals (`SimpleProposal`, new edge objects referenced as `-400000000`, `-400000001`, …).
  The build command is sent from `guiUpdate` (tested in game).
- The GUI hook `content/gui/construction/tools/auto_signals_tool.script.lua` (a `construction_tool`
  without menu entry) patches the vanilla `construction_react_util`: the four options of every
  signal definition keep one value for all categories, every change is written into the
  `defaultIndex` of the same option of all signals. Saving them with `app.saveUserdata` is not
  allowed for mods in game ("directory … not available or invalid"), so they last until the game is closed.

Every job logs a line like
`[auto_signals] signal 136245: 750 m, replace true, walked 28 edges (2444 m), stop: switch, new signals: 2, removed: 3`
to `stdout.txt`.

## Files

- `mod.json` – mod id and run script
- `strings.json` – tool option texts in all 13 game languages
- `content/mod.script.lua` – adds the tool options to the signal constructions
- `content/auto_signals/auto_signals.gs.lua` + `.script.lua` – the game script
- `content/gui/construction/tools/auto_signals_tool.res.lua` + `.script.lua` – remembers the tool options
- `_metadata/` – name, description (all game languages), preview image

All texts are written by `_tools/auto_signals/add_translations.py` (edit there, then run it).

## Changelog

- **1.5** – the distance setting is now a minimum spacing; signals are evenly distributed over the available section. Default minimum spacing changed from 500 m to 350 m.

- **1.4** – the signal tool remembers the chosen options (distance, on/off, replace, direction) instead of going back to
  500 m, for all signal types until the game is closed (GUI hook). Offline test `_tools/auto_signals/test_gui_offline.py`.
- **1.3** – signals placed automatically get the settings (construction params) of the placed signal; fixes crashes
  with signal packs that need them (Pack de Signalisation SNCF, ModWerkstatt Bavarian signals) and keeps the side of
  Sided Signals. Fallback: empty params are filled with the signal's defaults (`loadScript` wrapper).
- **1.2** – on/off switch instead of "Off" on the distance slider (new param keys
  `auto_signals_enabled` / `auto_signals_spacing`); translations for all game languages
- **1.1** – new "Direction" option (Forward/Backward); updated description and preview image
- **1.0** – first release
