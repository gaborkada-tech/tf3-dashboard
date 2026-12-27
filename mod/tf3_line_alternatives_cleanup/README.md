# TF3 Line Alternatives Cleanup

## Purpose
One-time cleanup utility for Transport Fever 3. It removes only `alternativeTerminals`
from every stop on every player-owned line. It preserves the primary `terminal`,
station assignment, stop order, waypoints, cargo/load settings and other line data.

## Installation
1. Extract the `tf3_line_alternatives_cleanup` folder into the game's `mods` folder.
2. Enable the mod for the backed-up save.
3. In the mod's settings for that save, choose **Remove all alternatives**.
4. Load the save and let the simulation run briefly so the script can process lines
   in small batches (4 lines per simulation update).
5. Check `crash_dump/stdout.txt` for the completion message and totals.
6. Save to a NEW save slot after verifying the result.

The default option is **Do nothing**. The cleanup runs once per save because its
completion state is stored in the savegame. It does not re-run after completion.

## Important
- Use only on the backup copy first.
- This is a first test build and has not been run inside the game engine.
- If the game reports a script/API error, do not overwrite the backup save.
