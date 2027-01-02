"""TF3 Dashboard web server: serves the dashboard page and a JSON API over the SQLite database
filled by collector.py. Stdlib only.

    python server.py                 # http://localhost:8765
    python server.py --port 9000 --db D:/path/tf3_dashboard.db
"""
from __future__ import annotations

import argparse
import datetime
import json
import re
import math
import os
import shutil
import sqlite3
import sys
import threading
import time
import zipfile
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlparse

VERSION = "0.20.6"  # companion version (semver); build_release.py reads this line

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / "collector"))
import console  # noqa: E402
import tf3paths  # noqa: E402

DEFAULT_DB = tf3paths.DEFAULT_DB
STATIC = HERE / "static"
# music for the camera travelling: the player drops files in <companion>/music/, the browser plays them (the game
# has no "play this file" API). Served under /music/<name>; listed by /api/music.
MUSIC_DIR = tf3paths.ROOT / "music"
MUSIC_EXT = {".mp3": "audio/mpeg", ".ogg": "audio/ogg", ".m4a": "audio/mp4", ".wav": "audio/wav", ".flac": "audio/flac"}

_local = threading.local()
DB_PATH: Path = DEFAULT_DB
# Per-process high-water cache for ship industry stock. Values are (max_stock, last_snapshot_id).
_ship_stock_max_cache: dict[tuple[int, tuple[int, ...], int], tuple[int, int]] = {}
# Keep a stock-record purchase request stable across small stock fluctuations.
# Cleared only when an empty, not-yet-proven ship is observed on that line.
_ship_purchase_pending: set[tuple[int, int, tuple[int, ...], int]] = set()
_ship_stock_max_lock = threading.Lock()
# folder watched by the mod for dashboard -> game commands (same folder as live.lua); resolved in main()
CMD_DIR: Path | None = None
CMD_DIR_FIXED = False          # True when --cmd-dir / config.json / env pins the folder
_cmd_dir_checked = [0.0]
CMD_DISABLED = False
_cmd_lock = threading.Lock()
_AUTO_BUY_LOCK = threading.RLock()
_AUTO_BUY_STATE: dict = {"enabled": False, "pending": {}, "enabled_sell": False, "pending_sell": {}, "last_buy_day": {}, "last_sell_day": {}}
_AUTO_BUY_THREAD_STARTED = False
# Requests are answered only when the Host header names this server. Without this check a page whose domain is made
# to resolve to 127.0.0.1 (DNS rebinding) could read the whole API and post to it from the player's own browser.
LOCAL_HOSTS = {"127.0.0.1", "localhost", "::1"}
ALLOWED_HOSTS: set[str] = set(LOCAL_HOSTS)   # + --host when it names one address; filled in main()
SERVER_PORT = tf3paths.DEFAULT_PORT
_cmd_seq = [int(__import__("time").time() * 1000) % 1_000_000_000]

# commands the mod accepts (mirror of COMMANDS in dashboard_export.script.lua) -> required args
ALLOWED_CMDS = {
    "set_speed": ("speed",), "set_calendar_speed": ("factor",), "pause": (), "toggle_pause": (), "ping": (),
    "focus_entity": ("entity",), "focus_position": ("x", "y"), "follow_entity": ("entity",),
    "set_camera": ("x", "y", "dist"),  # mod rev 7+
    "camera_path": ("points",), "camera_stop": (), "camera_tour": (), "camera_cutscene": ("file",), "follow_view": ("entity",),  # travelling
    "horn": (),  # args.vehicle or args.line
    "select_entity": ("entity",), "open_line_manager": ("line",), "close_windows": (),
    "vehicle_stop": ("vehicle",), "vehicle_start": ("vehicle",), "vehicle_reverse": ("vehicle",),
    "vehicle_depart": ("vehicle",), "vehicle_to_depot": ("vehicle",),
    "vehicle_buy": ("line",), "vehicle_sell": ("vehicle",),
    # lines (departure configuration of stops, whole-line vehicle actions, rename)
    "line_set_stop": ("line", "stop"), "line_set_all_stops": ("line",), "line_set_terminals": ("line", "stop", "main"),
    "line_stop_all": ("line",), "line_start_all": ("line",), "line_all_to_depot": ("line",),
    "rename_entity": ("entity", "name"),
    "set_feature": ("feature", "on"),  # mod rev 25+: switch a part of the export for this game
}


# camera_cutscene: a keyframe file is Lua, so only a resource of the game or of an active mod ("<modid>::/path.lua")
# is passed on, never a file path. The mod applies the same rule (cutsceneFile in dashboard_export.script.lua); this
# copy only gives a clear error before anything is written.
CUTSCENE_RESOURCE = re.compile(r"[A-Za-z0-9_-]*::/[A-Za-z0-9_\-/.]+\.lua")


def cutscene_file(f) -> str:
    if not isinstance(f, str) or not f or len(f) > 200:
        raise ValueError("missing argument: file")
    if ".." in f or "\\" in f or not CUTSCENE_RESOURCE.fullmatch(f):
        raise ValueError("camera_cutscene: file must be a resource path, <modid>::/path.lua")
    return f


def lua_literal(v) -> str:
    if v is None:
        return "nil"
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, (int, float)):
        return repr(v)
    if isinstance(v, str):
        return '"' + v.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n") + '"'
    if isinstance(v, dict):
        return "{ " + ", ".join(f"[{lua_literal(k)}] = {lua_literal(x)}" for k, x in v.items()) + " }"
    if isinstance(v, (list, tuple)):
        return "{ " + ", ".join(lua_literal(x) for x in v) + " }"
    raise TypeError(type(v))


def cmd_dir() -> Path | None:
    """Folder the mod polls for commands: the one given with --cmd-dir, else the folder of the most recent live file
    (re-resolved at most every 10 s: mod rev 27 writes to heightmaps, revs 9-26 to towns_industries, rev 8 to dashboard_export, and the
    player may update the mod while the server runs)."""
    global CMD_DIR
    if CMD_DIR_FIXED:
        return CMD_DIR
    now = time.time()
    if CMD_DIR is None or now - _cmd_dir_checked[0] > 10:
        _cmd_dir_checked[0] = now
        found = tf3paths.export_dir()
        if found is not None:
            CMD_DIR = found
    return CMD_DIR


def write_command(cmd: str, args: dict) -> dict:
    """Write cmd.lua for the mod. Returns {"id", "cmd"} or raises ValueError."""
    if CMD_DISABLED:
        raise ValueError("commands disabled (--no-cmd)")
    d = cmd_dir()
    if d is None:
        raise ValueError("Transport Fever 3 userdata folder not found (start the game with the mod once, or set export_dir in config.json)")
    if cmd not in ALLOWED_CMDS:
        raise ValueError(f"unknown command: {cmd}")
    for k in ALLOWED_CMDS[cmd]:
        if k not in args:
            raise ValueError(f"missing argument: {k}")
    if cmd == "camera_cutscene":
        cutscene_file(args["file"])
    clean = {}
    # the camera commands carry a ground track: up to a few thousand points / indices (a line along its rails);
    # everything else stays small
    big = 4000 if cmd in ("camera_tour", "camera_path") else 64
    for k, v in args.items():
        if isinstance(v, (int, float, bool)) or v is None:
            clean[k] = v
        elif isinstance(v, str) and len(v) < 200:
            clean[k] = v
        elif isinstance(v, list) and len(v) <= big and all(isinstance(x, (int, float)) for x in v):
            clean[k] = v
        elif isinstance(v, dict) and len(v) <= 8 and all(isinstance(x, (int, float)) and isinstance(kk, str) for kk, x in v.items()):
            clean[k] = v  # e.g. main = {station, terminal}
        elif isinstance(v, list) and len(v) <= big and all(isinstance(x, dict) and len(x) <= 8 and all(isinstance(y, (int, float, bool)) and isinstance(kk, str) for kk, y in x.items()) for x in v):
            clean[k] = v  # e.g. alternatives = [{station, terminal}, ...], route = [{x, y}, ...]
        else:
            console.say(f"command {cmd}: argument {k} dropped (unsupported shape or too big)", "warn")
    with _cmd_lock:
        _cmd_seq[0] += 1
        cid = _cmd_seq[0]
        body = "function data()\nreturn " + lua_literal({"id": cid, "cmd": cmd, "args": clean}) + "\nend\n"
        d.mkdir(parents=True, exist_ok=True)
        target = tf3paths.file_in(d, "cmd")
        tmp = target.with_suffix(".tmp")
        tmp.write_text(body, encoding="utf-8")
        tmp.replace(target)  # atomic rename: the mod never sees a half-written file
    return {"id": cid, "cmd": cmd}


_activity_seq = [0]


def write_activity(line=None, quiet=False, town=None) -> dict:
    """Write activity.lua: a hint that the player is interacting with the dashboard. The mod uses it to do its heavy
    work (slow cycle, big file writes) right now, while the player looks at the second screen. Not a command: it is
    sent whatever 'Permit game control' says, and the mod only changes *when* it works, never what it does."""
    d = cmd_dir()
    if d is None:
        raise ValueError("Transport Fever 3 userdata folder not found")
    with _cmd_lock:
        _activity_seq[0] += 1
        aid = _activity_seq[0]
        hint = {"id": aid, "t": time.time()}
        if isinstance(line, int) and not isinstance(line, bool) and line > 0:
            hint["line"] = line  # the line whose panel is open: the mod collects its detail (terminals, waiting; rev 30)
            if quiet:
                hint["quiet"] = True  # periodic refresh of that detail only: no relaxed budget, no slow cycle restart
        if isinstance(town, int) and not isinstance(town, bool) and town > 0:
            hint["town"] = town  # the town whose panel is open: the mod refreshes its reachability (rev 30)
        body = "function data()\nreturn " + lua_literal(hint) + "\nend\n"
        d.mkdir(parents=True, exist_ok=True)
        target = tf3paths.file_in(d, "activity")
        tmp = target.with_suffix(".tmp")
        tmp.write_text(body, encoding="utf-8")
        tmp.replace(target)
    return {"id": aid}


def _auto_buy_path() -> Path:
    return DB_PATH.parent / "auto_vehicle_buy.json"


def _auto_buy_save_locked() -> None:
    path = _auto_buy_path()
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(".tmp")
    tmp.write_text(json.dumps(_AUTO_BUY_STATE, ensure_ascii=False, indent=2), encoding="utf-8")
    tmp.replace(path)


def _auto_buy_load() -> None:
    global _AUTO_BUY_STATE
    try:
        value = json.loads(_auto_buy_path().read_text(encoding="utf-8"))
        if isinstance(value, dict):
            _AUTO_BUY_STATE = {
                "enabled": value.get("enabled") is True,
                "pending": value.get("pending") if isinstance(value.get("pending"), dict) else {},
                "enabled_sell": value.get("enabled_sell") is True,
                "pending_sell": value.get("pending_sell") if isinstance(value.get("pending_sell"), dict) else {},
                "last_buy_day": value.get("last_buy_day") if isinstance(value.get("last_buy_day"), dict) else {},
                # Older versions used one shared daily limit. Preserve it for both actions on upgrade day.
                "last_sell_day": value.get("last_sell_day") if isinstance(value.get("last_sell_day"), dict)
                                 else dict(value.get("last_buy_day")) if isinstance(value.get("last_buy_day"), dict) else {},
            }
    except (OSError, ValueError):
        pass


def api_auto_buy(q: dict) -> dict:
    with _AUTO_BUY_LOCK:
        return {"enabled": _AUTO_BUY_STATE["enabled"],
                "pending": len(_AUTO_BUY_STATE["pending"]),
                "days_required": 2, "daily_limit": 1}


def api_auto_sell(q: dict) -> dict:
    with _AUTO_BUY_LOCK:
        return {"enabled": _AUTO_BUY_STATE["enabled_sell"],
                "pending": len(_AUTO_BUY_STATE["pending_sell"]),
                "days_required": 2, "daily_limit": 1}


def set_auto_buy(body: dict) -> dict:
    if not isinstance(body.get("enabled"), bool):
        raise ValueError("enabled must be true or false")
    with _AUTO_BUY_LOCK:
        _AUTO_BUY_STATE["enabled"] = body["enabled"]
        # Disabling cancels all accumulated waiting time: re-enabling starts a fresh two-day period.
        if not body["enabled"]:
            _AUTO_BUY_STATE["pending"] = {}
        _auto_buy_save_locked()
        return api_auto_buy({})


def set_auto_sell(body: dict) -> dict:
    if not isinstance(body.get("enabled"), bool):
        raise ValueError("enabled must be true or false")
    with _AUTO_BUY_LOCK:
        _AUTO_BUY_STATE["enabled_sell"] = body["enabled"]
        # Disabling cancels accumulated sell waiting time; re-enabling starts a fresh two-day period.
        if not body["enabled"]:
            _AUTO_BUY_STATE["pending_sell"] = {}
        _auto_buy_save_locked()
        return api_auto_sell({})


def _auto_vehicle_mark_action(gid: int, day_number: int, action: str) -> None:
    """Record a manual or automatic buy/sell against that action's independent daily limit."""
    if action not in ("buy", "sell"):
        return
    with _AUTO_BUY_LOCK:
        key = "last_buy_day" if action == "buy" else "last_sell_day"
        _AUTO_BUY_STATE[key][str(gid)] = day_number
        _auto_buy_save_locked()


def _auto_buy_worker() -> None:
    while True:
        try:
            with _AUTO_BUY_LOCK:
                buy_enabled = _AUTO_BUY_STATE["enabled"]
                sell_enabled = _AUTO_BUY_STATE["enabled_sell"]
            if (buy_enabled or sell_enabled) and not CMD_DISABLED:
                live = _live_state()
                gid = live.get("latest_gid")
                if live.get("fresh") and live.get("age_s") is not None and float(live["age_s"]) < 20 and gid is not None:
                    snap = one("""SELECT game_time_ms, year, month, day, speed, accept_commands
                                  FROM snapshot WHERE game_id=? ORDER BY snapshot_id DESC LIMIT 1""", (gid,))
                    if snap and all(snap.get(k) is not None for k in ("year", "month", "day")):
                        day_number = datetime.date(int(snap["year"]), int(snap["month"]), int(snap["day"])).toordinal()
                        needs = api_vehicle_needs({})
                        active_buy, active_sell = {}, {}
                        for line in needs.get("lines", []):
                            kind = line.get("vehicle_type")
                            if kind not in ("BUS", "TRAM"):
                                continue
                            line_id = int(line["line_id"])
                            base = {"game_id": int(gid), "vehicle_type": kind,
                                    "line_id": line_id, "line_name": line.get("line_name")}
                            if int(line.get("buy_count") or 0) > 0:
                                key = f"{gid}:{kind}:{line_id}"
                                active_buy[key] = base
                            # Sell only when the dashboard's final recommendation is sell.
                            # A buy_sell recommendation prioritizes adding capacity, not removing a vehicle.
                            sell_ids = line.get("sell_vehicle_ids") or []
                            if line.get("recommendation") == "sell" and sell_ids:
                                key = f"{gid}:{kind}:{line_id}"
                                active_sell[key] = {**base, "vehicle_id": int(sell_ids[0])}
                        with _AUTO_BUY_LOCK:
                            buy_enabled = _AUTO_BUY_STATE["enabled"]
                            sell_enabled = _AUTO_BUY_STATE["enabled_sell"]
                            buy_pending = _AUTO_BUY_STATE["pending"]
                            sell_pending = _AUTO_BUY_STATE["pending_sell"]
                            if not buy_enabled:
                                buy_pending.clear()
                            if not sell_enabled:
                                sell_pending.clear()
                            # Drop vanished requests. A changed vehicle target restarts the sell timer.
                            for pending, active in ((buy_pending, active_buy), (sell_pending, active_sell)):
                                for key in list(pending):
                                    if key.startswith(f"{gid}:") and key not in active:
                                        del pending[key]
                                for key, item in active.items():
                                    old = pending.get(key)
                                    target_changed = (old and "vehicle_id" in item
                                                      and old.get("vehicle_id") != item.get("vehicle_id"))
                                    if not isinstance(old, dict) or day_number < int(old.get("first_day", day_number)) or target_changed:
                                        pending[key] = {**item, "first_day": day_number}
                                    else:
                                        pending[key].update(item)
                            ready = []
                            if float(snap.get("speed") or 0) > 0 and snap.get("accept_commands") == 1:
                                for action, pending in (("buy", buy_pending), ("sell", sell_pending)):
                                    enabled = buy_enabled if action == "buy" else sell_enabled
                                    if not enabled:
                                        continue
                                    for key, item in pending.items():
                                        if not key.startswith(f"{gid}:"):
                                            continue
                                        first_day = int(item.get("first_day", day_number))
                                        if day_number - first_day >= 2:
                                            ready.append((first_day, item["line_id"], item["vehicle_type"], action, key, item))
                                last_buy_day = int(_AUTO_BUY_STATE["last_buy_day"].get(str(gid), -1))
                                last_sell_day = int(_AUTO_BUY_STATE["last_sell_day"].get(str(gid), -1))
                                # Loading an older save moves the calendar backwards; reset each limit independently.
                                if day_number < last_buy_day:
                                    last_buy_day = day_number - 1
                                    _AUTO_BUY_STATE["last_buy_day"][str(gid)] = last_buy_day
                                if day_number < last_sell_day:
                                    last_sell_day = day_number - 1
                                    _AUTO_BUY_STATE["last_sell_day"][str(gid)] = last_sell_day
                                if ready:
                                    ready.sort(key=lambda x: (x[0], x[1], x[2], x[3]))
                                    for _, line_id, vehicle_type, action, key, item in ready:
                                        last_action_day = last_buy_day if action == "buy" else last_sell_day
                                        if day_number <= last_action_day:
                                            continue
                                        try:
                                            if action == "buy":
                                                write_command("vehicle_buy", {"line": int(line_id)})
                                                console.say(f"automatic vehicle purchase sent: {vehicle_type} line #{line_id}", "ok")
                                                last_buy_day = day_number
                                                _AUTO_BUY_STATE["last_buy_day"][str(gid)] = day_number
                                                buy_pending[key]["last_purchase_day"] = day_number
                                            else:
                                                write_command("vehicle_sell", {"vehicle": int(item["vehicle_id"])})
                                                console.say(f"automatic vehicle sale sent: {vehicle_type} vehicle #{item['vehicle_id']} (line #{line_id})", "ok")
                                                last_sell_day = day_number
                                                _AUTO_BUY_STATE["last_sell_day"][str(gid)] = day_number
                                                sell_pending.pop(key, None)
                                            break  # at most one action of each type per game day
                                        except (ValueError, OSError) as exc:
                                            console.say(f"automatic vehicle {action} failed: {exc}", "warn")
                            _auto_buy_save_locked()
        except (sqlite3.Error, ValueError, TypeError, KeyError) as exc:
            console.say(f"automatic vehicle action check failed: {exc}", "warn")
        time.sleep(10)


def db() -> sqlite3.Connection:
    con = getattr(_local, "con", None)
    if con is None:
        con = sqlite3.connect(f"file:{DB_PATH}?mode=ro", uri=True, check_same_thread=False)
        con.row_factory = sqlite3.Row
        _local.con = con
    return con


def rows(sql: str, args: tuple = ()) -> list[dict]:
    out = []
    for r in db().execute(sql, args):
        d = dict(r)
        for k, v in d.items():
            if isinstance(v, float) and (math.isnan(v) or math.isinf(v)):
                d[k] = None
        out.append(d)
    return out


def one(sql: str, args: tuple = ()) -> dict | None:
    r = rows(sql, args)
    return r[0] if r else None


_gone_cols: set[str] = set()


def _alive(table: str, alias: str) -> str:
    """SQL fragment keeping the entities still in the game: `station`, `industry` and `depot` rows are never deleted
    (the history keeps their name), the collector stamps `gone` when the mod stops exporting them (bulldozed, closed
    and removed). A database the new collector has not opened yet (dashboard started on an old copy) has no such
    column: filter nothing then, never fail. Only a positive answer is cached, the collector may add the column later."""
    if table not in _gone_cols:
        if "gone" not in {r["name"] for r in rows(f"PRAGMA table_info({table})")}:
            return ""
        _gone_cols.add(table)
    return f" AND {alias}.gone IS NULL"


def _not_wh(alias: str) -> str:
    """SQL fragment leaving warehouses out of an `industry` query: mod rev 29+ exports them in the industries section
    (is_warehouse = 1) so stations can name them and show their piles, but they are not industries (no level,
    production, rules). A database without the column (older collector) holds no warehouse: filter nothing."""
    if "industry.is_warehouse" not in _gone_cols:
        if "is_warehouse" not in {r["name"] for r in rows("PRAGMA table_info(industry)")}:
            return ""
        _gone_cols.add("industry.is_warehouse")
    return f" AND {alias}.is_warehouse IS NULL"


# ---------------------------------------------------------------- API
def api_overview(q: dict) -> dict:
    # no database file yet (the collector creates it at the first snapshot) or no snapshot: the page shows the
    # checklist instead of the dashboard. Must not raise: a 503 here hid the checklist behind "server unreachable"
    if not DB_PATH.exists():
        return {"empty": True, "version": VERSION}
    try:
        live = _live_state()
        gid = _gid()
        snap = one("SELECT * FROM snapshot WHERE game_id=? ORDER BY snapshot_id DESC LIMIT 1", (gid,)) if gid >= 0 else None
    except sqlite3.Error:
        snap = None
    if not snap:
        return {"empty": True, "version": VERSION}
    sid = snap["snapshot_id"]
    # offline: the pages show the last known situation of a save; the figures are for thinking, not for acting
    offline = not live["fresh"] or gid != live["latest_gid"]
    fin = one("SELECT * FROM finance WHERE snapshot_id=?", (sid,)) or {}
    comp = one("SELECT c.* FROM company c JOIN snapshot s USING(snapshot_id) WHERE s.game_id=? ORDER BY snapshot_id DESC LIMIT 1", (gid,)) or {}
    prev = one("""SELECT f.balance, s.real_time FROM finance f JOIN snapshot s USING(snapshot_id)
                  WHERE s.game_id=? AND s.snapshot_id < ? ORDER BY s.snapshot_id DESC LIMIT 1 OFFSET 29""", (gid, sid))
    veh = one("""SELECT COUNT(*) n, SUM(vs.state='EN_ROUTE') en_route, SUM(vs.state='AT_TERMINAL') at_terminal,
                 SUM(vs.state='IN_DEPOT') in_depot, SUM(vs.state='GOING_TO_DEPOT') to_depot, SUM(vs.no_path) no_path,
                 SUM(vs.user_stopped) stopped, SUM(vs.load) load, SUM(v.capacity) capacity, AVG(vs.maintenance) maint,
                 SUM(vs.maintenance < 0.5) worn
                 FROM vehicle_state vs JOIN vehicle v ON v.vehicle_id=vs.vehicle_id AND v.game_id=? WHERE vs.snapshot_id=?""", (gid, sid)) or {}
    alerts = rows("SELECT kind, COUNT(*) n FROM alert WHERE snapshot_id=? AND kind<>'town_problem' GROUP BY kind", (sid,))
    errors = rows("SELECT section, error FROM snapshot_error WHERE snapshot_id=?", (sid,))
    game = one("SELECT g.*, (SELECT COUNT(*) FROM snapshot s WHERE s.game_id=g.game_id) snapshots FROM game g WHERE g.game_id=?", (gid,))
    ack = None
    if snap.get("cmd_ack"):
        try:
            ack = json.loads(snap["cmd_ack"])
        except ValueError:
            ack = None
    d = cmd_dir()
    pending = tf3paths.file_in(d, "cmd").exists() if d else False
    camera = None  # None = mod rev 6 (no camera export): the views panel says so
    if snap.get("camera"):
        try:
            camera = json.loads(snap["camera"])
        except ValueError:
            camera = None
    if game and game.get("reloads"):
        try:
            game["reloads"] = json.loads(game["reloads"])
        except ValueError:
            game["reloads"] = []
    return {"snapshot": snap, "finance": fin, "company": comp, "vehicles": veh, "alerts": alerts, "errors": errors,
            "game": game, "balance_prev": prev, "lang": (game or {}).get("lang"), "version": VERSION, "camera": camera,
            "live": {"fresh": live["fresh"], "age_s": live["age_s"], "offline": offline, "selected": _selected_game["gid"] is not None,
                     "has_other": (one("SELECT COUNT(*) n FROM game") or {}).get("n", 0) > 1},
            "collector_errors": _collector_errors(),
            "commands": {"enabled": not CMD_DISABLED, "accepted": 0 if offline else snap.get("accept_commands"), "ack": ack, "pending": pending}}


def _features(gid) -> dict | None:
    """Feature switches of the newest live.lua that carried them (mod rev 25+): {on, param}, None before."""
    try:
        r = one("SELECT features FROM snapshot WHERE game_id=? AND features IS NOT NULL ORDER BY snapshot_id DESC LIMIT 1", (gid,))
        f = json.loads(r["features"]) if r else None
    except (sqlite3.Error, TypeError, ValueError):
        f = None
    return f if isinstance(f, dict) else None


def api_cost(q: dict) -> dict:
    """Cost gauge (mod rev 24+): the mod's time per frame, split by part of the export, from the last reports
    (one per minute in live.lua, stored in snapshot.cost). Averaged over the last ?n reports (default 10)."""
    gid = _gid()
    try:
        n = max(1, min(60, int(q.get("n", ["10"])[0])))
    except (TypeError, ValueError):
        n = 10
    try:
        recs = rows("SELECT s.real_time, s.cost FROM snapshot s WHERE s.game_id=? AND s.cost IS NOT NULL ORDER BY s.snapshot_id DESC LIMIT ?", (gid, n))
    except sqlite3.Error:
        recs = []
    reps = []
    for r in recs:
        try:
            c = json.loads(r["cost"])
        except (TypeError, ValueError):
            continue
        if isinstance(c, dict) and c.get("frames"):
            c["at"] = r["real_time"]
            reps.append(c)
    if not reps:
        return {"reports": 0, "features": _features(gid)}
    # the first minute(s) after a load hold one-off work (first slow cycle at full speed, terrain export): kept
    # apart as the load peak, out of the averages, as soon as there is a regular report to show instead
    warm = [c for c in reps if c.get("warmup")]
    steady = [c for c in reps if not c.get("warmup")]
    load_peak = max((c.get("max_frame_ms") or 0 for c in warm), default=None)
    if steady:
        reps = steady
    frames = sum(c.get("frames") or 0 for c in reps)
    span = sum(c.get("window_s") or 0 for c in reps)
    parts: dict = {}
    for c in reps:
        for p in c.get("parts") or []:
            if not isinstance(p, dict) or not p.get("name"):
                continue
            a = parts.setdefault(p["name"], {"name": p["name"], "ms": 0.0, "n": 0, "max_ms": 0.0})
            a["ms"] += p.get("ms") or 0
            a["n"] += p.get("n") or 0
            a["max_ms"] = max(a["max_ms"], p.get("max_ms") or 0)
    total = sum(c.get("total_ms") or 0 for c in reps)
    out = sorted(parts.values(), key=lambda x: -x["ms"])
    for a in out:
        a["per_frame_ms"] = a["ms"] / frames if frames else None
        a["share"] = a["ms"] / total if total else None
    return {"reports": len(reps), "span_s": span, "frames": frames, "fps": frames / span if span else None,
            "per_frame_ms": total / frames if frames else None, "frame_ms": 1000 * span / frames if frames else None,
            "max_frame_ms": max(c.get("max_frame_ms") or 0 for c in reps), "parts": out,
            "size": reps[0].get("size") or {}, "last_at": reps[0]["at"], "version": VERSION,
            "warmup": not steady, "load_peak_ms": load_peak if steady else None, "features": _features(gid)}


def api_finance(q: dict) -> dict:
    # ?all=1 (the Excel export): every row of the game, neither capped nor thinned
    limit = 10 ** 9 if (q.get("all") or ["0"])[0] == "1" else _limit(q, 600)
    gid = _gid()
    rng = _range(q)
    series = _merged_series(
        gid, rng, limit,
        detail_sql="""SELECT snapshot_id, real_time, game_time_ms, year, month, day,
                      passengers_transported, cargo_transported FROM v_finance_series WHERE game_id=? AND real_time >= ?
                      ORDER BY snapshot_id DESC LIMIT ?""",
        agg_sql="""SELECT bucket, n, game_time_ms, year, month, day, passengers_transported, cargo_transported
                   FROM agg_finance_min WHERE game_id=? AND bucket >= ? ORDER BY bucket""")
    # company figures come with the slow export (one row per ~30 s, kept 14 days): same range as the charts above
    comp = rows("""SELECT s.snapshot_id, s.real_time, s.game_time_ms, s.year, s.month, s.day, c.total_score, c.total_assets, c.debt, c.number_of_lines,
                   c.total_stations, c.track_length_m, c.road_length_m
                   FROM company c JOIN snapshot s USING(snapshot_id) WHERE s.game_id=? AND s.real_time >= ?
                   ORDER BY s.snapshot_id DESC LIMIT ?""", (gid, _since_iso(q), limit))
    comp.reverse()
    _stamp(comp)
    return {"series": series, "company": comp}


_JOURNAL_RE = re.compile(r"^\s*(?:(\d{1,2})/)?(?:(\d{1,2})/)?(\d{2,4})\s*(?:-\s*(?:(\d{1,2})/)?(?:(\d{1,2})/)?(\d{2,4}))?\s*$")


def _journal_bounds(label: str, ref_year: int | None) -> tuple[int, int] | None:
    """Period bounds (start, end) in game months since year 0, from the engine's header. Forms seen: "1920",
    "1943 - 1946", "9/87 - 11/87", "4/88", "1/3/90 - 16/3/90" (day/month/yy), "16/3/90 - 31/3/90".
    Two-digit years take the century of ref_year (the game year when the file was written)."""
    m = _JOURNAL_RE.match(label or "")
    if not m:
        return None
    a1, a2, ay, b1, b2, by = m.groups()

    def year(y: str) -> int:
        v = int(y)
        if len(y) <= 2 and ref_year:
            c = ref_year - ref_year % 100
            v += c
            if v > ref_year + 1:
                v -= 100
        return v

    def part(d, mo, y):
        # "d/m/yy" -> day, month; "m/yy" -> month; "yyyy" -> whole year
        if d is not None and mo is not None:
            return year(y), int(mo), int(d)
        if d is not None:
            return year(y), int(d), None
        return year(y), None, None
    sy, sm, sd = part(a1, a2, ay)
    start = sy * 12 + ((sm or 1) - 1) + (((sd or 1) - 1) / 31)
    if by is None:
        if sm is None:
            end = start + 12
        elif sd is None:
            end = start + 1
        else:
            end = start + 0.5
    else:
        ey, em, ed = part(b1, b2, by)
        if em is None:
            end = ey * 12 + 12
        elif ed is None:
            end = ey * 12 + em  # inclusive month
        else:
            end = ey * 12 + (em - 1) + ((ed - 1) / 31)
    return start, end


def api_journal(q: dict) -> dict:
    """The game's accounting journal. ?view=window (the Finances window's own columns) or history
    (every column since the start of the game). {cols: [{col, label, start, end}], lines: {"transport/1/5/2/6": [...],
    "total": [...], ...}} where start/end are game months since year 0 (year*12 + month-1, fractional days).
    A whole 70-year history is ~45 columns x ~30 lines: one small payload."""
    gid = _gid()
    view = (q.get("view") or ["window"])[0]
    if view not in ("window", "history"):
        view = "window"
    cols = rows("SELECT col, label, game_year FROM finance_journal_col WHERE game_id=? AND view=? ORDER BY col", (gid, view))
    if not cols:
        return {"view": view, "cols": [], "lines": {}}
    n = cols[-1]["col"] + 1
    out_cols = []
    for c in cols:
        b = _journal_bounds(c["label"], c["game_year"])
        out_cols.append({"col": c["col"], "label": c["label"], "start": b[0] if b else None, "end": b[1] if b else None})
    lines: dict[str, list[int]] = {}
    for r in rows("SELECT col, kind, carrier, key, amount FROM finance_journal WHERE game_id=? AND view=?", (gid, view)):
        name = r["kind"] if r["carrier"] < 0 and not r["key"] else (
            f"{r['kind']}/{r['carrier']}/{r['key']}" if r["carrier"] >= 0 else f"{r['kind']}/{r['key']}")
        arr = lines.get(name)
        if arr is None:
            arr = lines[name] = [0] * n
        if 0 <= r["col"] < n:
            arr[r["col"]] = r["amount"]
    return {"view": view, "cols": out_cols, "lines": lines}

def api_models(q: dict) -> dict:
    """The vehicle model catalogue (mod rev 22): every model the game knows with the purchase window's figures,
    priced for `price_year`. ?available=1 keeps only the models purchasable at the latest snapshot's year."""
    gid = _gid()
    sql = "SELECT * FROM vehicle_model WHERE game_id=? AND (category IS NULL OR category <> 'placeholders')"  # the engine's stand-ins
    args: list = [gid]
    y = one("SELECT year FROM snapshot WHERE game_id=? ORDER BY snapshot_id DESC LIMIT 1", (gid,))
    year = y["year"] if y else None
    if (q.get("available") or ["0"])[0] == "1":
        if year is not None:
            sql += " AND (year_from IS NULL OR year_from <= ?) AND (year_to IS NULL OR year_to >= ?)"
            args += [year, year]
    models = rows(sql + " ORDER BY carrier, category, year_from, name", tuple(args))
    for m in models:
        if m.get("capacities"):
            try:
                m["capacities"] = json.loads(m["capacities"])
            except ValueError:
                m["capacities"] = None
    cargo = rows("SELECT cargo_id, name, key FROM cargo_type WHERE game_id=? ORDER BY cargo_id", (gid,))
    return {"models": models, "year": year, "cargo_types": cargo}


def api_alerts(q: dict) -> dict:
    snap = one("SELECT snapshot_id FROM snapshot ORDER BY snapshot_id DESC LIMIT 1")
    if not snap:
        return {"alerts": []}
    sid = snap["snapshot_id"]
    gid = _gid()
    # thrown_away_cargo: cargo could not be unloaded because the destination stock list had no room; this is not a ship-line signal.
    # town_problem: api.engine.util.town.getTownProblems() flags towns as "Disconnected" with no further detail and the
    # game's own UI never shows it; it is still stored but not displayed (see docs/DETAILS.md)
    # a warehouse throwing cargo away (mod rev 29+ exports warehouses with is_warehouse = 1): no Industries tab link
    wh_col = "si.is_warehouse" if _not_wh("si") else "NULL"
    al = rows(f"""SELECT a.*, 
                 COALESCE(l.name, v.name, t.name, i.name, si.name, '') AS entity_name,
                 si.industry_id AS industry_id, {wh_col} AS is_warehouse
                 FROM alert a
                 LEFT JOIN line l ON l.game_id=? AND l.line_id=a.entity_id AND a.kind IN ('line_problem','line_issue')
                 LEFT JOIN vehicle v ON v.game_id=? AND v.vehicle_id=a.entity_id AND a.kind IN ('vehicle_problem','blocked_train','no_path_vehicle')
                 LEFT JOIN town t ON t.game_id=? AND t.town_id=a.entity_id AND a.kind='town_problem'
                 LEFT JOIN industry i ON i.game_id=? AND i.industry_id=a.entity_id AND a.kind='closing_industry'
                 LEFT JOIN industry si ON si.game_id=? AND si.stock_list=a.entity_id AND a.kind='thrown_away_cargo'
                 WHERE a.snapshot_id=? AND a.kind<>'town_problem' ORDER BY a.kind, entity_name""", (gid, gid, gid, gid, gid, sid))
    # how long each alert has been present (consecutive snapshots)
    hist = rows("""SELECT kind, entity_id, COUNT(DISTINCT snapshot_id) n, MIN(s.real_time) since
                   FROM alert a JOIN snapshot s USING(snapshot_id)
                   WHERE s.game_id=? AND s.snapshot_id > (SELECT COALESCE(MAX(snapshot_id),0) FROM snapshot WHERE game_id=?) - 300
                   GROUP BY kind, entity_id""", (gid, gid))
    hmap = {(h["kind"], h["entity_id"]): h for h in hist}
    for a in al:
        h = hmap.get((a["kind"], a["entity_id"]))
        a["seen"] = h["n"] if h else 1
        a["since"] = h["since"] if h else None
    return {"alerts": al}


def api_lines(q: dict) -> dict:
    gid = _gid()
    # lines deleted in game stay in `line` (gone = snapshot of disappearance) for the history's names: hidden here.
    # The per-line MAX is scoped to this game's snapshots: the game reuses small entity ids across saves
    lines = rows("""SELECT l.line_id, l.name, l.color_r, l.color_g, l.color_b, l.transport_modes, l.custom_filters, l.reservation_priority, ls.*
                    FROM line l JOIN line_state ls ON ls.line_id=l.line_id
                    WHERE l.game_id=? AND l.gone IS NULL
                      AND ls.snapshot_id=(SELECT MAX(x.snapshot_id) FROM line_state x JOIN snapshot sx ON sx.snapshot_id=x.snapshot_id
                                          WHERE x.line_id=l.line_id AND sx.game_id=l.game_id)
                    ORDER BY l.name""", (gid,))
    sid_by_line = {l["line_id"]: l["snapshot_id"] for l in lines}
    # Correlated MAX per line (uses the (snapshot_id, line_id, cargo_id) primary key) instead of
    # "IN (SELECT MAX ... GROUP BY line_id)", which scanned the whole table through a temp b-tree.
    caps = rows("""SELECT lc.line_id, lc.cargo_id, ct.name AS cargo, ct.key AS cargo_key, lc.used, lc.capacity
                   FROM line l JOIN line_capacity lc ON lc.line_id=l.line_id
                        AND lc.snapshot_id=(SELECT MAX(x.snapshot_id) FROM line_capacity x JOIN snapshot sx ON sx.snapshot_id=x.snapshot_id
                                            WHERE x.line_id=l.line_id AND sx.game_id=l.game_id)
                   LEFT JOIN cargo_type ct ON ct.game_id=l.game_id AND ct.cargo_id=lc.cargo_id
                   WHERE l.game_id=? AND l.gone IS NULL""", (gid,))
    # speed = average of the vehicles currently en route (a vehicle waiting at a terminal would drag the line to 0)
    veh = rows(f"""SELECT vs.line_id, COUNT(*) n, SUM(vs.load) load, AVG(CASE WHEN vs.state='EN_ROUTE' THEN vs.speed_ms END) speed, SUM(vs.state='EN_ROUTE') en_route,
                         GROUP_CONCAT(DISTINCT v.carrier) carriers, GROUP_CONCAT(DISTINCT v.icon_type) icon_types
                  FROM vehicle_state vs LEFT JOIN vehicle v ON v.game_id=? AND v.vehicle_id=vs.vehicle_id
                  WHERE vs.snapshot_id=(SELECT MAX(x.snapshot_id) FROM vehicle_state x JOIN snapshot sx ON sx.snapshot_id=x.snapshot_id WHERE sx.game_id={int(gid)}) GROUP BY vs.line_id""", (gid,))
    vmap = {v["line_id"]: v for v in veh}
    stops = rows("""SELECT line_id, stop_index, name, station_group, station, terminal, load_mode, min_wait, max_wait, max_add_wait, waypoints,
                           force_unload, no_load, max_load, terminals, alternatives, waiting, gone
                    FROM line_stop WHERE game_id=? ORDER BY line_id, stop_index""", (gid,))
    for st in stops:
        for k in ("no_load", "max_load", "terminals", "alternatives", "waiting"):
            try:
                st[k] = json.loads(st[k]) if st.get(k) else []
            except (TypeError, ValueError):
                st[k] = []
    smap: dict[int, list] = {}
    stmap: dict[int, list] = {}
    for s in stops:
        smap.setdefault(s["line_id"], []).append(s["name"])
        stmap.setdefault(s["line_id"], []).append(s)
    cmap: dict[int, list] = {}
    for c in caps:
        if sid_by_line.get(c["line_id"]):
            cmap.setdefault(c["line_id"], []).append(c)
    for l in lines:
        l["live"] = vmap.get(l["line_id"])
        l["stop_names"] = smap.get(l["line_id"], [])
        l["stop_list"] = stmap.get(l["line_id"], [])
        l["capacities"] = cmap.get(l["line_id"], [])
        # a stop whose station was bulldozed (the game shows the line in red): the mod exports the line bare then
        l["broken"] = any(s.get("gone") for s in l["stop_list"])
    # average load over the last 12 months of game time: sum(used) / sum(capacity) over the samples (the game's own
    # "usage" formula, applied over time, as Line Manager Plus does in game). One sample per game time: snapshots taken
    # while the game is paused repeat the same values and would weigh more. `avg_load_full` = the history covers the
    # whole 12 months (else the average is since the first sample of this save).
    last = one("SELECT MAX(game_time_ms) AS t, MIN(game_time_ms) AS t0 FROM snapshot WHERE game_id=?", (gid,))
    if last and last["t"] is not None:
        bound = last["t"] - GAME_YEAR_MS
        avg = rows("""SELECT lc.line_id, SUM(lc.used) AS used, SUM(lc.capacity) AS cap
                      FROM line_capacity lc
                      WHERE lc.snapshot_id IN (SELECT MAX(snapshot_id) FROM snapshot WHERE game_id=? AND game_time_ms > ? GROUP BY game_time_ms)
                      GROUP BY lc.line_id""", (gid, bound))
        amap = {a["line_id"]: a for a in avg}
        full = last["t0"] is not None and last["t0"] <= bound
        for l in lines:
            a = amap.get(l["line_id"])
            l["avg_load"] = round(a["used"] / a["cap"], 4) if a and a["cap"] else None
            l["avg_load_full"] = full
    # average yearly balance over the last `years` (Settings) full financial years (the game's line Balance chart,
    # _line_finance): the current, unfinished year is left out. `avg_balance_years` = years actually averaged (fewer
    # for a younger line or save; the dashboard then marks the value with "~").
    years = _int_param(q, "years", 5, 1, 50)
    if last and last["t"] is not None:
        cur = int(last["t"] // GAME_YEAR_MS)
        fin = _line_finance(gid)
        for l in lines:
            pts = [p["balance"] for p in fin.get(l["line_id"], []) if cur - years <= p["col"] < cur]
            l["avg_balance"] = round(sum(pts) / len(pts)) if pts else None
            l["avg_balance_years"] = len(pts)
    cargo_types = rows("SELECT cargo_id, name, key FROM cargo_type WHERE game_id=? ORDER BY cargo_id", (gid,))
    return {"lines": lines, "cargo_types": cargo_types}





def api_vehicle_needs(q: dict) -> dict:
    """Bus, tram and passenger-train fleet advice from the latest game snapshots."""
    gid = _gid()
    vehicle_sid = one("SELECT MAX(x.snapshot_id) sid FROM vehicle_state x JOIN snapshot s USING(snapshot_id) WHERE s.game_id=?", (gid,))
    station_sid = one("SELECT MAX(x.snapshot_id) sid FROM station_state x JOIN snapshot s USING(snapshot_id) WHERE s.game_id=?", (gid,))
    if not vehicle_sid or vehicle_sid["sid"] is None:
        return {"lines": [], "summary": {"buy": 0, "sell": 0, "expand": 0, "expand_vehicles": 0, "buy_vehicles": 0, "sell_vehicles": 0, "ok": 0}, "empty": True}
    vsid = vehicle_sid["sid"]
    ssid = station_sid["sid"] if station_sid and station_sid["sid"] is not None else -1
    game_year_row = one("SELECT year FROM snapshot WHERE game_id=? ORDER BY snapshot_id DESC LIMIT 1", (gid,))
    game_year = game_year_row["year"] if game_year_row else None
    # Industry cargo is exported on its own cadence, independently of vehicle snapshots.
    # Never assume both sections share a snapshot_id: use the latest industry-cargo snapshot
    # belonging to this game, or a valid ship line can briefly appear as "industry not matched".
    industry_sid_row = one("""SELECT MAX(x.snapshot_id) sid
                              FROM industry_cargo x JOIN snapshot s USING(snapshot_id)
                              WHERE s.game_id=?""", (gid,))
    industry_sid = industry_sid_row["sid"] if industry_sid_row and industry_sid_row["sid"] is not None else -1

    # Buses are ROAD carriers with the Bus icon; trams have their own carrier.
    fleet = rows("""WITH fleet_rows AS (
                         SELECT vs.line_id,
                                CASE WHEN v.icon_type='Bus' THEN 'BUS' ELSE 'TRAM' END AS vehicle_type,
                                COALESCE(NULLIF(v.capacity, 0), NULLIF(vm.capacity, 0), 0) AS capacity,
                                vs.load, vs.state, vs.speed_ms
                         FROM vehicle v JOIN vehicle_state vs ON vs.vehicle_id=v.vehicle_id
                         LEFT JOIN (
                             SELECT game_id, key, MAX(capacity) AS capacity
                             FROM vehicle_model
                             WHERE capacity IS NOT NULL AND capacity > 0
                             GROUP BY game_id, key
                         ) vm ON vm.game_id=v.game_id AND vm.key=v.model_key
                         WHERE v.game_id=? AND vs.snapshot_id=? AND vs.line_id IS NOT NULL
                           AND (v.carrier='TRAM' OR (v.carrier='ROAD' AND v.icon_type='Bus'))
                     ),
                     fleet_caps AS (
                         SELECT *, MAX(capacity) OVER (PARTITION BY line_id, vehicle_type) AS line_largest_capacity
                         FROM fleet_rows
                     )
                     SELECT line_id, vehicle_type,
                            COUNT(*) AS vehicle_count,
                            SUM(CASE WHEN COALESCE(load,0)=0 THEN 1 ELSE 0 END) AS empty_count,
                            SUM(CASE WHEN state='EN_ROUTE' AND COALESCE(speed_ms,0)>0
                                          AND COALESCE(load,0)=0 THEN 1 ELSE 0 END) AS empty_moving,
                            SUM(CASE WHEN state='IN_DEPOT' THEN 1 ELSE 0 END) AS in_depot,
                            MAX(capacity) AS largest_capacity,
                            SUM(COALESCE(capacity, line_largest_capacity, 0)) AS total_capacity,
                            SUM(MAX(0, COALESCE(capacity, line_largest_capacity, 0) - COALESCE(load, 0))) AS total_free_capacity
                     FROM fleet_caps
                     GROUP BY line_id, vehicle_type""", (gid, vsid))
    # A save may use ships only; do not return early just because there are no bus/tram rows.
    fleet_by_line = {(r["line_id"], r["vehicle_type"]): r for r in fleet}

    # The collector stores line frequency as seconds between departures.
    line_headways = rows("""SELECT ls.line_id, ls.max_frequency AS headway_seconds
                            FROM line_state ls JOIN snapshot s USING(snapshot_id)
                            WHERE s.game_id=?
                              AND ls.snapshot_id=(SELECT MAX(x.snapshot_id)
                                                  FROM line_state x JOIN snapshot sx USING(snapshot_id)
                                                  WHERE sx.game_id=s.game_id AND x.line_id=ls.line_id)""", (gid,))
    headway_by_line = {int(r["line_id"]): float(r["headway_seconds"])
                       for r in line_headways if r.get("headway_seconds") is not None and float(r["headway_seconds"]) > 0}
    # User-confirmed TF3 time scale: 1 year = 12 minutes = 720 seconds.
    # Require at least 6 months (360 seconds) between successive train-pair purchases.
    train_year_seconds = 720
    train_min_purchase_age_seconds = 360

    # Use the purchase timestamp from the game's own vehicle age helper (oldest consist part).
    current_bus_rows = rows("""SELECT vs.vehicle_id, vs.line_id, v.purchase_time
                               FROM vehicle v JOIN vehicle_state vs ON vs.vehicle_id=v.vehicle_id
                               WHERE v.game_id=? AND vs.snapshot_id=? AND v.carrier='ROAD'
                                 AND v.icon_type='Bus' AND vs.line_id IS NOT NULL""", (gid, vsid))
    current_bus_lines = {int(r["vehicle_id"]): int(r["line_id"]) for r in current_bus_rows}
    bus_purchase_times = {
        int(r["vehicle_id"]): int(r["purchase_time"])
        for r in current_bus_rows if r.get("purchase_time") is not None
    }
    current_ship_rows = rows("""SELECT vs.vehicle_id,vs.line_id,v.purchase_time
                                FROM vehicle v JOIN vehicle_state vs ON vs.vehicle_id=v.vehicle_id
                                WHERE v.game_id=? AND vs.snapshot_id=? AND vs.line_id IS NOT NULL
                                  AND (upper(v.carrier) IN ('WATER','SHIP') OR lower(COALESCE(v.icon_type,''))='ship')""",
                             (gid,vsid))
    current_ship_lines = {int(r["vehicle_id"]): int(r["line_id"]) for r in current_ship_rows}
    ship_purchase_times = {
        int(r["vehicle_id"]): int(r["purchase_time"])
        for r in current_ship_rows if r.get("purchase_time") is not None
    }
    current_game_time_row = one("SELECT game_time_ms FROM snapshot WHERE snapshot_id=?", (vsid,))
    current_game_time_ms = int(current_game_time_row["game_time_ms"]) if current_game_time_row and current_game_time_row.get("game_time_ms") is not None else None

    # Passenger cargo has the language-neutral key "passengers".
    passenger_ids = {int(r["cargo_id"]) for r in rows(
        "SELECT cargo_id FROM cargo_type WHERE game_id=? AND lower(COALESCE(key,''))='passengers'", (gid,))}
    # Add passenger ships to the same fleet-advice pipeline as buses. Exclude cargo
    # ship lines even when they also have a passenger-capable vehicle model.
    if passenger_ids:
        passenger_placeholders = ",".join("?" for _ in passenger_ids)
        passenger_ship_fleet = rows(f"""WITH latest_capacity AS (
                                      SELECT lc.line_id, lc.cargo_id
                                      FROM line_capacity lc JOIN snapshot sx USING(snapshot_id)
                                      WHERE sx.game_id=? AND lc.snapshot_id=(
                                        SELECT MAX(x.snapshot_id) FROM line_capacity x
                                        JOIN snapshot sy USING(snapshot_id)
                                        WHERE sy.game_id=sx.game_id AND x.line_id=lc.line_id)
                                    ), ship_rows AS (
                                      SELECT vs.line_id,
                                             COALESCE(NULLIF(v.capacity,0),NULLIF(vm.capacity,0),0) AS capacity,
                                             vs.load,vs.state,vs.speed_ms
                                      FROM vehicle v JOIN vehicle_state vs ON vs.vehicle_id=v.vehicle_id
                                      LEFT JOIN vehicle_model vm ON vm.game_id=v.game_id AND vm.key=v.model_key
                                      WHERE v.game_id=? AND vs.snapshot_id=? AND vs.line_id IS NOT NULL
                                        AND (upper(v.carrier) IN ('WATER','SHIP') OR lower(COALESCE(v.icon_type,''))='ship')
                                        AND EXISTS (SELECT 1 FROM latest_capacity lc
                                                    WHERE lc.line_id=vs.line_id AND lc.cargo_id IN ({passenger_placeholders}))
                                        AND NOT EXISTS (SELECT 1 FROM latest_capacity lc
                                                        WHERE lc.line_id=vs.line_id AND lc.cargo_id NOT IN ({passenger_placeholders}))
                                    )
                                    SELECT line_id,'SHIP' AS vehicle_type,COUNT(*) AS vehicle_count,
                                           SUM(CASE WHEN COALESCE(load,0)=0 THEN 1 ELSE 0 END) AS empty_count,
                                           SUM(CASE WHEN state='EN_ROUTE' AND COALESCE(speed_ms,0)>0
                                                     AND COALESCE(load,0)=0 THEN 1 ELSE 0 END) AS empty_moving,
                                           SUM(CASE WHEN state='IN_DEPOT' THEN 1 ELSE 0 END) AS in_depot,
                                           MAX(capacity) AS largest_capacity,
                                           SUM(capacity) AS total_capacity,
                                           SUM(MAX(0,capacity-COALESCE(load,0))) AS total_free_capacity
                                    FROM ship_rows GROUP BY line_id""",
                                   (gid,gid,vsid,*sorted(passenger_ids),*sorted(passenger_ids)))
        for ship in passenger_ship_fleet:
            fleet_by_line[(int(ship["line_id"]),"SHIP")] = ship

    # Passenger demand must be line-specific. station_state.waiting is the total for the
    # whole station, so using it makes every line calling there see the same demand.
    # line_stop.waiting is exported per line and stop; it is refreshed on the slow
    # line-data cadence (about every 10 seconds).
    station_rows = rows("""SELECT st.station_group, st.name, t.name AS town_name
                           FROM station st
                           LEFT JOIN town t ON t.game_id=st.game_id AND t.town_id=st.town_id
                           WHERE st.game_id=? AND st.gone IS NULL AND st.station_group IS NOT NULL""", (gid,))
    station_meta: dict[int, dict] = {}
    for st in station_rows:
        group = st["station_group"]
        info = station_meta.setdefault(group, {"town_name": None, "station_name": st.get("name")})
        if not info.get("town_name") and st.get("town_name"):
            info["town_name"] = st["town_name"]

    stops = rows("""SELECT line_id, stop_index, station_group, name, waiting
                    FROM line_stop WHERE game_id=? AND gone IS NULL
                    ORDER BY line_id, stop_index""", (gid,))
    stop_by_line: dict[int, list] = {}
    for stop in stops:
        meta = station_meta.get(stop["station_group"], {})
        waiting_pax = 0
        try:
            entries = json.loads(stop["waiting"]) if stop.get("waiting") else []
            if isinstance(entries, list):
                for item in entries:
                    if not isinstance(item, dict):
                        continue
                    try:
                        cargo_id = int(item.get("cargo_type"))
                    except (TypeError, ValueError):
                        continue
                    if cargo_id in passenger_ids:
                        waiting_pax += int(item.get("total") or 0)
        except (TypeError, ValueError, json.JSONDecodeError):
            pass
        stop_by_line.setdefault(stop["line_id"], []).append({
            "stop_name": stop.get("name") or meta.get("station_name"),
            "station_group": stop.get("station_group"),
            "town_name": meta.get("town_name"),
            "waiting_pax": waiting_pax,
        })

    names = {r["line_id"]: r["name"] for r in rows(
        "SELECT line_id, name FROM line WHERE game_id=? AND gone IS NULL", (gid,))}
    result = []
    summary = {"buy": 0, "sell": 0, "expand": 0, "expand_vehicles": 0, "buy_vehicles": 0, "sell_vehicles": 0, "shrink": 0, "shrink_carriages": 0, "ok": 0}
    for (line_id, vehicle_type), v in fleet_by_line.items():
        line_stops = stop_by_line.get(line_id, [])
        # Trams use peak-stop demand; buses only serve the first (city) stop.
        demand_stop = (line_stops[0] if line_stops else {}) if vehicle_type in ("BUS","SHIP") else max(
            line_stops, key=lambda x: x["waiting_pax"], default={})
        waiting = int(demand_stop.get("waiting_pax") or 0)
        # Tram purchase decisions use all passengers waiting across this line's stops,
        # not only the busiest stop. Compare that demand with the fleet's remaining
        # (capacity minus current load) capacity across every assigned tram.
        line_waiting = sum(int(x.get("waiting_pax") or 0) for x in line_stops)
        free_capacity = float(v.get("total_free_capacity") or 0)
        largest_capacity = v.get("largest_capacity")
        vehicle_count = int(v.get("vehicle_count") or 0)
        empty_count = int(v.get("empty_count") or 0)
        empty_moving = int(v.get("empty_moving") or 0)
        in_depot = int(v.get("in_depot") or 0)

        sell_vehicles = []
        sell_vehicle_ids = []
        buy_count = 0
        if vehicle_type == "TRAM":
            # Keep the existing tram policy unchanged.
            reserve_empty = max(1, math.ceil(waiting / largest_capacity)) if largest_capacity and largest_capacity > 0 else 1
            candidates = rows("""SELECT vs.line_id, v.vehicle_id, v.name
                                 FROM vehicle v JOIN vehicle_state vs ON vs.vehicle_id=v.vehicle_id
                                 WHERE v.game_id=? AND vs.snapshot_id=? AND v.carrier='TRAM'
                                   AND vs.line_id=? AND vs.state='EN_ROUTE'
                                   AND COALESCE(vs.speed_ms,0)>0 AND COALESCE(vs.load,0)=0
                                 ORDER BY COALESCE(vs.maintenance,1) DESC, v.name, v.vehicle_id""",
                              (gid, vsid, line_id))
            sell_candidates = candidates[reserve_empty:] if len(candidates) > reserve_empty else []
            sell_vehicles = [x.get("name") or f"#{x['vehicle_id']}" for x in sell_candidates]
            sell_vehicle_ids = [int(x["vehicle_id"]) for x in sell_candidates]
            if (largest_capacity is not None and waiting > largest_capacity
                    and line_waiting > free_capacity and empty_moving == 0):
                # Buy only when both demand thresholds are exceeded and no empty tram
                # is already moving on the line to pick up the waiting passengers.
                sell_vehicles = []
                sell_vehicle_ids = []
                recommendation = "buy"
                buy_count = 1
            elif sell_vehicles:
                recommendation = "sell"
            else:
                recommendation = "ok"
        elif vehicle_type in ("BUS","SHIP"):
            # Buses and passenger ships share the same fleet policy: capacity deficit,
            # six-minute headway target with a six-minute purchase cooldown, and safe
            # removal of empty returners while retaining enough capacity and frequency.
            capacity = float(largest_capacity or 0)
            total_capacity = vehicle_count * capacity
            required_count = max(1, math.ceil(waiting / capacity)) if capacity > 0 else 1
            capacity_buy_count = math.ceil((waiting - total_capacity) / capacity) if capacity > 0 and waiting > total_capacity else 0
            headway_seconds = headway_by_line.get(int(line_id))
            vehicle_lines = current_bus_lines if vehicle_type == "BUS" else current_ship_lines
            purchase_times = bus_purchase_times if vehicle_type == "BUS" else ship_purchase_times
            youngest_vehicle_age_seconds = None
            if current_game_time_ms is not None:
                ages_ms = [
                    current_game_time_ms - purchase_times[vid]
                    for vid, assigned_line in vehicle_lines.items()
                    if assigned_line == int(line_id) and vid in purchase_times
                ]
                if ages_ms:
                    youngest_vehicle_age_seconds = max(0, min(ages_ms) / 1000.0)
            frequency_buy = (
                headway_seconds is not None
                and headway_seconds > 360
                and vehicle_count > 0
                and youngest_vehicle_age_seconds is not None
                and youngest_vehicle_age_seconds >= 360
            )
            buy_count = max(capacity_buy_count, 1 if frequency_buy else 0)
            if vehicle_type == "BUS":
                candidates = rows("""SELECT v.vehicle_id,v.name,COALESCE(v.capacity,0) AS capacity
                                     FROM vehicle v JOIN vehicle_state vs ON vs.vehicle_id=v.vehicle_id
                                     WHERE v.game_id=? AND vs.snapshot_id=? AND v.carrier='ROAD' AND v.icon_type='Bus'
                                       AND vs.line_id=? AND vs.state='EN_ROUTE'
                                       AND COALESCE(vs.speed_ms,0)>0 AND COALESCE(vs.load,0)=0
                                       AND EXISTS (SELECT 1 FROM vehicle_state old
                                                   JOIN snapshot os USING(snapshot_id)
                                                   WHERE os.game_id=v.game_id AND old.vehicle_id=v.vehicle_id
                                                     AND old.line_id=vs.line_id AND COALESCE(old.load,0)>0)
                                     ORDER BY COALESCE(v.capacity,0),v.name,v.vehicle_id""",(gid,vsid,line_id))
            else:
                candidates = rows("""SELECT v.vehicle_id,v.name,COALESCE(NULLIF(v.capacity,0),NULLIF(vm.capacity,0),0) AS capacity
                                     FROM vehicle v JOIN vehicle_state vs ON vs.vehicle_id=v.vehicle_id
                                     LEFT JOIN vehicle_model vm ON vm.game_id=v.game_id AND vm.key=v.model_key
                                     WHERE v.game_id=? AND vs.snapshot_id=?
                                       AND (upper(v.carrier) IN ('WATER','SHIP') OR lower(COALESCE(v.icon_type,''))='ship')
                                       AND vs.line_id=? AND vs.state='EN_ROUTE'
                                       AND COALESCE(vs.speed_ms,0)>0 AND COALESCE(vs.load,0)=0
                                       AND EXISTS (SELECT 1 FROM vehicle_state old
                                                   JOIN snapshot os USING(snapshot_id)
                                                   WHERE os.game_id=v.game_id AND old.vehicle_id=v.vehicle_id
                                                     AND old.line_id=vs.line_id AND COALESCE(old.load,0)>0)
                                     ORDER BY COALESCE(v.capacity,0),v.name,v.vehicle_id""",(gid,vsid,line_id))
            remaining_capacity = total_capacity
            remaining_count = vehicle_count
            max_sell = max(0,vehicle_count-required_count)
            for candidate in candidates:
                if len(sell_vehicles) >= max_sell:
                    break
                if remaining_count - 1 < required_count or headway_seconds is None or remaining_count <= 1:
                    break
                projected_headway_after_sale = headway_seconds * vehicle_count / (remaining_count - 1)
                if projected_headway_after_sale > 360:
                    break
                if remaining_capacity - capacity < waiting:
                    continue
                sell_vehicles.append(candidate.get("name") or f"#{candidate['vehicle_id']}")
                sell_vehicle_ids.append(int(candidate["vehicle_id"]))
                remaining_capacity -= capacity
                remaining_count -= 1
            if sell_vehicles and buy_count:
                recommendation = "buy_sell"
            elif sell_vehicles:
                recommendation = "sell"
            elif buy_count:
                recommendation = "buy"
            else:
                recommendation = "ok"
        else:
            # Bus demand is measured at the first (city) stop. Every assigned bus contributes
            # its capacity, regardless of whether it is moving, stopped, loaded, empty, or in depot.
            # Individual vehicle revenue is not exported; a previous non-zero load on this same
            # line is the available evidence that an empty returning bus has carried passengers.
            capacity = float(largest_capacity or 0)
            # Bus capacity is normalized per vehicle: fleet size multiplied by the
            # largest bus capacity on the line. Do not rely on per-vehicle capacity
            # metadata, which may be zero/missing for empty buses in the export.
            total_capacity = vehicle_count * capacity
            # A bus supply line must retain at least one bus even when nobody is waiting.
            required_count = max(1, math.ceil(waiting / capacity)) if capacity > 0 else 1

            # Keep the existing capacity-deficit purchase rule. Also buy one bus when
            # the current headway is over six minutes, then wait at least six in-game
            # minutes after that bus joins the line before recommending the next one.
            capacity_buy_count = math.ceil((waiting - total_capacity) / capacity) if capacity > 0 and waiting > total_capacity else 0
            headway_seconds = headway_by_line.get(int(line_id))
            youngest_bus_age_seconds = None
            if current_game_time_ms is not None:
                ages_ms = [
                    current_game_time_ms - bus_purchase_times[vid]
                    for vid, assigned_line in current_bus_lines.items()
                    if assigned_line == int(line_id) and vid in bus_purchase_times
                ]
                if ages_ms:
                    youngest_bus_age_seconds = max(0, min(ages_ms) / 1000.0)
            frequency_buy = (
                headway_seconds is not None
                and headway_seconds > 360
                and vehicle_count > 0
                and youngest_bus_age_seconds is not None
                and youngest_bus_age_seconds >= 360
            )
            buy_count = max(capacity_buy_count, 1 if frequency_buy else 0)

            candidates = rows("""SELECT v.vehicle_id, v.name, COALESCE(v.capacity,0) AS capacity
                                 FROM vehicle v JOIN vehicle_state vs ON vs.vehicle_id=v.vehicle_id
                                 WHERE v.game_id=? AND vs.snapshot_id=? AND v.carrier='ROAD' AND v.icon_type='Bus'
                                   AND vs.line_id=? AND vs.state='EN_ROUTE'
                                   AND COALESCE(vs.speed_ms,0)>0 AND COALESCE(vs.load,0)=0
                                   AND EXISTS (SELECT 1 FROM vehicle_state old
                                               JOIN snapshot os USING(snapshot_id)
                                               WHERE os.game_id=v.game_id AND old.vehicle_id=v.vehicle_id
                                                 AND old.line_id=vs.line_id AND COALESCE(old.load,0)>0)
                                 ORDER BY COALESCE(v.capacity,0), v.name, v.vehicle_id""", (gid, vsid, line_id))

            # Sell only the eligible empty returners, and never reduce either the remaining
            # fleet count below ceil(waiting / largest bus capacity) or its capacity below demand.
            remaining_capacity = total_capacity
            remaining_count = vehicle_count
            max_sell = max(0, vehicle_count - required_count)
            for candidate in candidates:
                if len(sell_vehicles) >= max_sell:
                    break
                # Never sell if removing this bus would push the projected headway
                # above six minutes. Re-evaluate against the remaining fleet each time.
                if remaining_count - 1 < required_count:
                    break
                if headway_seconds is None or remaining_count <= 1:
                    break
                projected_headway_after_sale = headway_seconds * vehicle_count / (remaining_count - 1)
                if projected_headway_after_sale > 360:
                    break
                # Every bus is counted at the line's largest bus capacity.
                candidate_capacity = capacity
                if remaining_capacity - candidate_capacity < waiting:
                    continue
                sell_vehicles.append(candidate.get("name") or f"#{candidate['vehicle_id']}")
                sell_vehicle_ids.append(int(candidate["vehicle_id"]))
                remaining_capacity -= candidate_capacity
                remaining_count -= 1

            if sell_vehicles and buy_count:
                recommendation = "buy_sell"
            elif sell_vehicles:
                recommendation = "sell"
            elif buy_count:
                recommendation = "buy"
            else:
                recommendation = "ok"

        summary["buy"] += int(buy_count > 0)
        summary["sell"] += int(bool(sell_vehicles))
        summary["buy_vehicles"] += buy_count
        summary["sell_vehicles"] += len(sell_vehicles)
        summary["ok"] += int(recommendation == "ok")
        result.append({
            "line_id": line_id, "line_name": names.get(line_id) or f"#{line_id}",
            "town_name": next((s.get("town_name") for s in line_stops if s.get("town_name")), None),
            "vehicle_type": vehicle_type, "vehicle_count": vehicle_count,
            "tram_count": vehicle_count, "empty_moving": empty_moving,
            "in_depot": in_depot, "sell_vehicles": sell_vehicles, "sell_vehicle_ids": sell_vehicle_ids, "buy_count": buy_count,
            "stop_name": demand_stop.get("stop_name"), "waiting": waiting,
            "line_waiting": line_waiting if vehicle_type == "TRAM" else waiting,
            "free_capacity": free_capacity if vehicle_type == "TRAM" else None,
            "capacity": largest_capacity, "total_capacity": v.get("total_capacity"),
            "headway_seconds": headway_by_line.get(int(line_id)) if vehicle_type in ("BUS","SHIP") else None,
            "youngest_bus_age_seconds": youngest_vehicle_age_seconds if vehicle_type == "BUS" else None,
            "youngest_ship_age_seconds": youngest_vehicle_age_seconds if vehicle_type == "SHIP" else None,
            "recommendation": recommendation,
        })
    passenger_line_ids: set[int] = set()
    if passenger_ids:
        passenger_line_ids = {int(x["line_id"]) for x in rows("""SELECT lc.line_id
            FROM line_capacity lc JOIN snapshot s USING(snapshot_id)
            WHERE s.game_id=? AND lc.cargo_id IN (%s)
              AND lc.snapshot_id=(SELECT MAX(x.snapshot_id) FROM line_capacity x
                                  JOIN snapshot sx USING(snapshot_id)
                                  WHERE sx.game_id=s.game_id AND x.line_id=lc.line_id)""" %
            ",".join("?" for _ in passenger_ids), (gid, *sorted(passenger_ids)))}
        # A passenger line may have no line_capacity row until its first passenger
        # delivery. Detect it from its assigned stops' passenger-capable terminals too.
        passenger_line_ids.update(int(x["line_id"]) for x in rows("""SELECT DISTINCT ls.line_id
            FROM line_stop ls
            JOIN station st ON st.game_id=ls.game_id AND st.station_group=ls.station_group
            WHERE ls.game_id=? AND ls.gone IS NULL AND st.gone IS NULL
              AND COALESCE(st.is_pax, CASE WHEN st.is_cargo=1 THEN 0 ELSE 1 END)=1""", (gid,)))

    # Passenger trains are expanded by adding one carriage to each full train.
    # Waiting passengers are intentionally ignored; only the train's own load factor matters.
    train_rows = rows("""SELECT vs.line_id, v.vehicle_id, v.name, v.model, v.capacity, v.parts, v.purchase_time,
                                v.capacities, vs.load, vs.state, vs.speed_ms
                         FROM vehicle v JOIN vehicle_state vs ON vs.vehicle_id=v.vehicle_id
                         WHERE v.game_id=? AND vs.snapshot_id=? AND vs.line_id IS NOT NULL
                           AND v.carrier='RAIL'
                           AND v.icon_type IN ('TrainSteam','TrainElectric','TrainDiesel')""",
                      (gid, vsid))
    # Current passenger capacity reported by the line export. This updates immediately
    # after adding carriages, while per-vehicle capacities can remain stale until boarding starts.
    line_passenger_capacity = {
        int(r["line_id"]): int(r["capacity"] or 0)
        for r in rows("""SELECT lc.line_id, SUM(lc.capacity) AS capacity
                         FROM line_capacity lc JOIN snapshot s USING(snapshot_id)
                         WHERE s.game_id=? AND lc.cargo_id IN (%s)
                           AND lc.snapshot_id=(SELECT MAX(x.snapshot_id) FROM line_capacity x
                                               JOIN snapshot sx USING(snapshot_id)
                                               WHERE sx.game_id=s.game_id AND x.line_id=lc.line_id)
                         GROUP BY lc.line_id""" % ",".join("?" for _ in passenger_ids),
                      (gid, *sorted(passenger_ids)))
    } if passenger_ids else {}
    passenger_train_by_line: dict[int, list] = {}
    # Count every assigned train on a passenger-capable line before deriving
    # per-train capacity. Some exports have neither v.capacity nor v.capacities,
    # while line_capacity still contains the authoritative line-wide total.
    passenger_train_count_by_line: dict[int, int] = {}
    for train in train_rows:
        if train["line_id"] in passenger_line_ids:
            passenger_train_count_by_line[train["line_id"]] = passenger_train_count_by_line.get(train["line_id"], 0) + 1

    for train in train_rows:
        if train["line_id"] not in passenger_line_ids:
            continue
        try:
            caps = json.loads(train.get("capacities") or "{}")
        except (TypeError, ValueError, json.JSONDecodeError):
            caps = {}
        if not isinstance(caps, dict):
            caps = {}
        passenger_capacity = sum(int(caps.get(str(cid), 0) or 0) for cid in passenger_ids)
        # Some exports omit the per-cargo map and the vehicle's total capacity.
        # In that case, distribute the authoritative line-wide passenger capacity
        # evenly across all trains assigned to the passenger service.
        if passenger_capacity <= 0:
            passenger_capacity = int(train.get("capacity") or 0)
        if passenger_capacity <= 0:
            line_capacity = line_passenger_capacity.get(int(train["line_id"]), 0)
            train_count = passenger_train_count_by_line.get(train["line_id"], 0)
            if line_capacity > 0 and train_count > 0:
                passenger_capacity = line_capacity // train_count
        if passenger_capacity <= 0:
            continue
        train["passenger_capacity"] = passenger_capacity
        passenger_train_by_line.setdefault(train["line_id"], []).append(train)

    for line_id, trains in passenger_train_by_line.items():
        # The line export updates its aggregate passenger capacity immediately after
        # carriage changes; per-vehicle capacities can remain stale. When all trains
        # on a line have the same consist (same parts), distribute the authoritative
        # line capacity evenly across them. This avoids treating stale per-vehicle
        # values as real capacity differences.
        parts = {t.get("parts") for t in trains}
        line_capacity = line_passenger_capacity.get(int(line_id), 0)
        if line_capacity > 0 and len(trains) > 0 and len(parts) == 1 and next(iter(parts)):
            per_train_capacity = line_capacity / len(trains)
            if per_train_capacity.is_integer():
                for train in trains:
                    train["passenger_capacity"] = int(per_train_capacity)

        # A full train gets one additional carriage. Recommend the actual train(s),
        # not another locomotive or a new train pair.
        full_trains = []
        shrink_trains = []
        shrink_carriages = 0
        all_trains_loaded_and_moving = (
            bool(trains)
            and len(trains) == passenger_train_count_by_line.get(line_id, 0)
            and all(
                t.get("state") == "EN_ROUTE" and float(t.get("speed_ms") or 0) > 0 and int(t.get("load") or 0) > 0
                for t in trains
            )
        )
        peak_load = 0
        peak_capacity = 0
        peak_ratio = 0.0
        for train in trains:
            capacity = int(train.get("passenger_capacity") or 0)
            load = int(train.get("load") or 0)
            ratio = load / capacity if capacity > 0 else 0.0
            if peak_capacity == 0 or ratio > peak_ratio:
                peak_ratio, peak_load, peak_capacity = ratio, load, capacity
            if capacity > 0 and load >= capacity:
                full_trains.append(train.get("name") or f"#{train['vehicle_id']}")
        # Parts contain the locomotive first, followed by the carriages.
        # Keep only enough coaches to carry the current load while retaining at
        # least one free passenger place; a whole spare coach is not required.
        if not full_trains and all_trains_loaded_and_moving:
            for train in trains:
                parts_text = train.get("parts") or ""
                parts = [part.strip() for part in parts_text.split(",") if part.strip()]
                # Locomotive units use train/*; passenger coaches use waggon/*.
                # Fall back to "everything after the first part" for older/custom exports.
                coach_parts = [part for part in parts if part.lstrip("-").startswith("waggon/")]
                carriage_count = len(coach_parts) if coach_parts else max(0, len(parts) - 1)
                capacity = int(train.get("passenger_capacity") or 0)
                load = int(train.get("load") or 0)
                if carriage_count < 2 or capacity <= 0 or load <= 0:
                    continue
                capacity_per_carriage = capacity / carriage_count
                # Strictly more capacity than the current load is required:
                # if the remaining train would be exactly full, retain one more coach.
                keep_carriages = min(
                    carriage_count,
                    math.floor((load * carriage_count) / capacity) + 1
                )
                removable = max(0, carriage_count - keep_carriages)
                if removable >= 1:
                    shrink_trains.append({
                        "vehicle_id": int(train["vehicle_id"]),
                        "name": train.get("name") or f"#{train['vehicle_id']}",
                        "remove": removable,
                        "current_carriages": carriage_count,
                        "keep_carriages": keep_carriages,
                    })
                    shrink_carriages += removable
        trains_capacity = sum(int(t.get("passenger_capacity") or 0) for t in trains)
        headway_seconds = headway_by_line.get(int(line_id))
        youngest_train_age_seconds = None
        if current_game_time_ms is not None:
            train_ages_ms = [
                current_game_time_ms - int(t["purchase_time"])
                for t in trains if t.get("purchase_time") is not None
            ]
            if train_ages_ms:
                youngest_train_age_seconds = max(0, min(train_ages_ms) / 1000.0)

        # Passenger services run as paired trains (one in each direction). Add one
        # complete pair when the line's headway exceeds a financial year, but do not
        # offer another pair until the youngest assigned train is at least six months old.
        buy_count = 2 if (
            len(trains) >= 2
            and headway_seconds is not None
            and headway_seconds > train_year_seconds
            and youngest_train_age_seconds is not None
            and youngest_train_age_seconds >= train_min_purchase_age_seconds
        ) else 0
        recommendation = "buy" if buy_count else "expand" if full_trains else "shrink" if shrink_trains else "ok"
        summary["buy"] = summary.get("buy", 0) + int(buy_count > 0)
        summary["buy_vehicles"] = summary.get("buy_vehicles", 0) + buy_count
        summary["expand"] = summary.get("expand", 0) + int(bool(full_trains))
        summary["expand_vehicles"] = summary.get("expand_vehicles", 0) + len(full_trains)
        summary["shrink"] = summary.get("shrink", 0) + int(bool(shrink_trains))
        summary["shrink_carriages"] = summary.get("shrink_carriages", 0) + shrink_carriages
        summary["ok"] += int(not buy_count and not full_trains and not shrink_trains)
        reasons = []
        if buy_count:
            reasons.append(
                f"Add one passenger train pair: line headway {headway_seconds:.0f}s exceeds "
                f"12 months ({train_year_seconds}s); youngest train age is "
                f"{youngest_train_age_seconds:.0f}s (minimum 6 months: {train_min_purchase_age_seconds:.0f}s)."
            )
        if full_trains:
            reasons.append("Add one carriage to each full train: " + ", ".join(full_trains))
        if shrink_trains:
            reasons.append(
                f"Remove {shrink_carriages} carriages in total; retain capacity above the current passenger load. "
                + ", ".join(f'{x["name"]}: remove {x["remove"]}' for x in shrink_trains)
            )
        if not reasons:
            reasons.append(
                "Carriage reduction is checked only when every train is moving and carrying passengers."
                if not all_trains_loaded_and_moving else
                "No passenger train on this line is at 100% occupancy or has at least two removable spare carriages."
            )
        result.append({
            "line_id": line_id, "line_name": names.get(line_id) or f"#{line_id}",
            "town_name": None, "vehicle_type": "TRAIN", "vehicle_count": len(trains),
            "tram_count": len(trains), "empty_moving": 0, "in_depot": 0,
            "sell_vehicles": [], "expand_vehicles": full_trains, "shrink_vehicles": shrink_trains,
            "shrink_carriages": shrink_carriages, "buy_count": buy_count,
            "stop_name": None, "waiting": 0, "capacity": peak_capacity or None,
            "load": peak_load, "load_ratio": peak_ratio, "line_capacity": line_capacity, "train_capacity": trains_capacity,
            "headway_seconds": headway_seconds, "youngest_train_age_seconds": youngest_train_age_seconds,
            "suggested_vehicle": next((x.get("model") for x in trains if x.get("model")), None),
            "suggested_vehicle_count": buy_count,
            "recommendation": recommendation, "recommendation_reason": " ".join(reasons),
        })


    # A paired passenger service has two trains on the same line, one for each direction.
    # Only recommend shortening when every train in that pair can lose a carriage.
    for train_line in (x for x in result if x.get("vehicle_type") == "TRAIN"):
        shrink_trains = train_line.get("shrink_vehicles") or []
        if shrink_trains and len(shrink_trains) != int(train_line.get("vehicle_count") or 0):
            train_line["shrink_vehicles"] = []
            train_line["shrink_carriages"] = 0
            train_line["recommendation"] = "buy" if int(train_line.get("buy_count") or 0) > 0 else "ok"
            paired_note = "Carriage reduction is shown only when both trains in this passenger pair can remove carriages."
            train_line["recommendation_reason"] = (
                paired_note + (" " + train_line["recommendation_reason"] if train_line.get("buy_count") else "")
            )

    # Recalculate shrink counters after applying the paired-train rule.
    summary["shrink"] = 0
    summary["shrink_carriages"] = 0
    for train_line in (x for x in result if x.get("vehicle_type") == "TRAIN"):
        summary["shrink"] += int(bool(train_line.get("shrink_vehicles")))
        summary["shrink_carriages"] += int(train_line.get("shrink_carriages") or 0)

    # Reuse the active rail/warehouse assignments: a port warehouse may unload to a
    # connected rail receiver instead of a consumer located directly beside the port.
    supply = api_supply_chain(q)

    result.sort(key=lambda x: ({"buy_sell": 0, "buy": 0, "review": 0, "expand": 0, "sell": 1, "shrink": 1, "ok": 2}[x["recommendation"]],
                               (x["town_name"] or "").casefold(), x["line_name"].casefold()))
    # Freight consist changes are surfaced here as well as on the Supply Chain tab.
    # The helper is defined later in this module but is available when requests execute.
    freight_adjustments = [
        route for route in (supply.get("active_routes") or [])
        if (
            (route.get("adjustment") or {}).get("status") in ("increase", "decrease")
            or (
                (route.get("adjustment") or {}).get("status") == "discontinue_export"
                and route.get("delivery_observed") is True
            )
        )
    ]
    return {"lines": result, "summary": summary, "empty": False,
            "freight_adjustments": freight_adjustments}

def api_line_history(q: dict) -> dict:
    lid = int(q["id"][0])
    gid = _gid()
    hist = rows("""SELECT s.real_time, s.game_time_ms, s.year, s.month, s.day, ls.vehicles, ls.persons_on_line, ls.pax_bad, ls.pax_total, ls.cargo_bad, ls.cargo_total,
                   ls.max_frequency, ls.throughput, ls.pax_avg_quality, ls.cargo_avg_quality FROM line_state ls JOIN snapshot s USING(snapshot_id)
                   WHERE s.game_id=? AND s.real_time >= ? AND ls.line_id=? ORDER BY s.snapshot_id DESC LIMIT ?""", (gid, _since_iso(q), lid, _limit(q, 300)))
    hist.reverse()
    _stamp(hist)
    # vehicles currently assigned to this line (latest snapshot) with the name of their next stop
    veh = rows(f"""SELECT v.vehicle_id, v.name, v.carrier, v.icon_type, v.model, v.model_key, v.parts, v.capacity, vs.state, vs.speed_ms, vs.load, vs.maintenance,
                  vs.stop_index, vs.no_path, vs.user_stopped, vs.days_in_depot, vs.days_at_terminal, st.name AS stop_name
                  FROM vehicle v JOIN vehicle_state vs ON vs.vehicle_id=v.vehicle_id
                  LEFT JOIN line_stop st ON st.game_id=v.game_id AND st.line_id=vs.line_id AND st.stop_index=vs.stop_index+1  -- game stopIndex is 0-based, line_stop is 1-based
                  WHERE v.game_id=? AND vs.line_id=? AND vs.snapshot_id=(SELECT MAX(x.snapshot_id) FROM vehicle_state x JOIN snapshot sx ON sx.snapshot_id=x.snapshot_id WHERE sx.game_id={int(gid)})
                  ORDER BY vs.stop_index, v.name""", (gid, lid))
    return {"history": hist, "vehicles": veh, "finance": _line_finance(gid, lid)}


def api_line_finance(q: dict) -> dict:
    """Every line's income / running costs per financial year (mod rev 23+), for the Excel export:
    {cols: [{col, label}], lines: [{line_id, name, points: [{col, label, income, cost, balance}]}]}."""
    gid = _gid()
    names = {r["line_id"]: r for r in rows("SELECT line_id, name, gone FROM line WHERE game_id=?", (gid,))}
    out = []
    for lid, pts in _line_finance(gid).items():
        n = names.get(lid) or {}
        if n.get("gone") is not None:
            continue
        out.append({"line_id": lid, "name": n.get("name") or f"#{lid}", "points": pts})
    out.sort(key=lambda r: str(r["name"]).lower())
    cols = sorted({p["col"] for l in out for p in l["points"]})
    labels = _fy_labels(gid)
    return {"cols": [{"col": c, "label": labels.get(c) or str(c + 1)} for c in cols], "lines": out}


def _fy_labels(gid: int) -> dict:
    """Financial year (game time, 1460 s of simulation each; 0 = the first) -> the game's own header for it, from the
    journal history (same ChartConfig as the line charts, so column i is the same year). The line chart's own labels
    (getChartLabel) name the calendar month at which the column starts, one column off from the journal's."""
    try:
        return {r["col"]: r["label"] for r in rows("SELECT col, label FROM finance_journal_col WHERE game_id=? AND view='history'", (gid,))}
    except Exception:
        return {}


def _line_finance(gid: int, lid: int | None = None) -> list | dict:
    """The game's line Balance chart, one point per financial year of game time (mod rev 23+), oldest first:
    [{col, label, income, cost, balance}], col = financial year since the start (0 = first; the chart's x), label = the
    journal's header for that year. Never regrouped by calendar year: the calendar can be slowed or paused while the
    simulation (and the money) goes on, so a calendar year holds anything from 0 to many financial years.
    Series 0 = income, 1 = running costs; costs are returned positive whatever sign the engine uses.
    With lid None: {line_id: [...]} for every line of the game."""
    try:
        pts = rows("SELECT line_id, series, idx, x, label, amount FROM line_finance WHERE game_id=?"
                   + (" AND line_id=?" if lid is not None else "") + " ORDER BY line_id, idx, series",
                   (gid, lid) if lid is not None else (gid,))
    except Exception:  # database older than the table (collector not restarted yet)
        return [] if lid is not None else {}
    by: dict[int, dict[int, dict]] = {}
    for p in pts:
        d = by.setdefault(p["line_id"], {}).setdefault(p["idx"], {"x": p["x"], "label": p["label"], "income": 0, "cost": 0})
        if p["series"] == 0:
            d["income"] = p["amount"]
        elif p["series"] == 1:
            d["cost"] = abs(p["amount"])
    labels = _fy_labels(gid)
    out = {}
    for l, m in by.items():
        out[l] = []
        for _, v in sorted(m.items()):
            if v["x"] is None:
                continue
            c = int(round(v["x"]))
            out[l].append({"col": c, "label": labels.get(c) or v["label"], "income": v["income"], "cost": v["cost"],
                           "balance": v["income"] - v["cost"]})
    return out.get(lid, []) if lid is not None else out


# Fleet history detail: one aggregate row per snapshot over every vehicle. A snapshot's vehicle rows never change
# once written, so each snapshot is summed once and kept here; a refresh only sums the snapshots that arrived since
# (was ~0.6 s of SQL per /api/fleet call, i.e. per refresh of Operations, the whole time the page is open).
_FLEET_SQL = """SELECT s.snapshot_id, s.real_time, s.game_time_ms, s.year, s.month, s.day,
                SUM(vs.state='EN_ROUTE') en_route, SUM(vs.state='AT_TERMINAL') at_terminal, SUM(vs.state='IN_DEPOT') in_depot,
                SUM(vs.load) load, SUM(v.capacity) capacity, AVG(CASE WHEN vs.state='EN_ROUTE' THEN vs.speed_ms END) avg_speed, AVG(vs.maintenance) maint
                FROM vehicle_state vs JOIN snapshot s USING(snapshot_id) JOIN vehicle v ON v.game_id=s.game_id AND v.vehicle_id=vs.vehicle_id
                WHERE s.game_id=? AND s.snapshot_id > ?
                GROUP BY s.snapshot_id ORDER BY s.snapshot_id"""
_fleet_cache: dict = {"gid": None, "rows": {}}
_fleet_lock = threading.Lock()


def _fleet_detail(gid: int) -> list[dict]:
    """Per-snapshot fleet aggregates still in the detail window, oldest first (cached, see _FLEET_SQL)."""
    with _fleet_lock:
        c = _fleet_cache
        if c["gid"] != gid:
            c["gid"], c["rows"] = gid, {}
        have = c["rows"]
        for r in rows(_FLEET_SQL, (gid, max(have) if have else -1)):
            have[r["snapshot_id"]] = r
        # the collector's retention deletes old detail: drop what is gone (cheap, primary key of vehicle_state)
        low = one("SELECT MIN(snapshot_id) m FROM vehicle_state")
        low = low["m"] if low and low["m"] is not None else None
        if low is None:
            have.clear()
        else:
            for k in [k for k in have if k < low]:
                del have[k]
        return [have[k] for k in sorted(have)][-DETAIL_FETCH_CAP:]


def api_fleet(q: dict) -> dict:
    """Fleet overview: counts by carrier/state, fill rate, worn vehicles, idle vehicles, recent history."""
    gid = _gid()
    sid = one("SELECT MAX(x.snapshot_id) sid FROM vehicle_state x JOIN snapshot sx ON sx.snapshot_id=x.snapshot_id WHERE sx.game_id=?", (gid,))
    sid = sid["sid"] if sid else None
    if sid is None:
        # no per-snapshot detail left (the detail window is 2 h): the current figures are unknown, but the
        # history is in the minute aggregates - give the charts that instead of an empty page
        rng = _range(q)
        hist = _merged_series(gid, rng, _limit(q, 400),
                              detail_sql="SELECT snapshot_id, real_time, game_time_ms FROM snapshot WHERE game_id=? AND real_time >= ? AND 0 LIMIT ?",
                              agg_sql="""SELECT bucket, n, game_time_ms, year, month, day, en_route, at_terminal, in_depot, load, capacity, avg_speed, maint
                                         FROM agg_fleet_min WHERE game_id=? AND bucket >= ? ORDER BY bucket""")
        if not hist:
            return {"empty": True}
        return {"by_carrier": [], "worn": [], "idle": [], "stuck": [], "history": hist, "capacity": None, "range": rng}
    by_carrier = rows("""SELECT v.carrier, COUNT(*) n, SUM(vs.state='EN_ROUTE') en_route, SUM(vs.state='AT_TERMINAL') at_terminal,
                         SUM(vs.state='IN_DEPOT') in_depot, SUM(vs.state='GOING_TO_DEPOT') to_depot,
                         SUM(vs.load) load, SUM(v.capacity) capacity, AVG(vs.maintenance) maint, SUM(vs.maintenance < 0.5) worn,
                         SUM(vs.no_path) no_path, SUM(vs.user_stopped) stopped, SUM(vs.running_cost) running_cost, SUM(vs.value) value,
                         AVG(CASE WHEN vs.state='EN_ROUTE' THEN vs.speed_ms END) avg_speed,
                         SUM(CASE WHEN vs.state='EN_ROUTE' AND vs.speed_ms < 0.5 THEN 1 ELSE 0 END) stuck
                         FROM vehicle_state vs JOIN vehicle v ON v.vehicle_id=vs.vehicle_id AND v.game_id=?
                         WHERE vs.snapshot_id=? GROUP BY v.carrier ORDER BY n DESC""", (gid, sid))
    worn = rows("""SELECT v.vehicle_id, v.name, v.carrier, v.icon_type, vs.maintenance, vs.value, vs.running_cost, l.name AS line_name
                   FROM vehicle_state vs JOIN vehicle v ON v.vehicle_id=vs.vehicle_id AND v.game_id=?
                   LEFT JOIN line l ON l.game_id=? AND l.line_id=vs.line_id
                   WHERE vs.snapshot_id=? AND vs.maintenance IS NOT NULL ORDER BY vs.maintenance ASC LIMIT 12""", (gid, gid, sid))
    idle = rows("""SELECT v.vehicle_id, v.name, v.carrier, v.icon_type, vs.state, vs.days_in_depot, vs.days_at_terminal, vs.user_stopped, vs.no_path, vs.line_id, l.name AS line_name
                   FROM vehicle_state vs JOIN vehicle v ON v.vehicle_id=vs.vehicle_id AND v.game_id=?
                   LEFT JOIN line l ON l.game_id=? AND l.line_id=vs.line_id
                   WHERE vs.snapshot_id=? AND (vs.days_in_depot > 2 OR vs.no_path = 1 OR vs.user_stopped = 1 OR vs.line_id IS NULL OR vs.line_id <= 0)
                   ORDER BY vs.no_path DESC, vs.days_in_depot DESC LIMIT 200""", (gid, gid, sid))
    # (days at a stop are not a reason to watch: a vehicle waiting for a full load is doing its job; a vehicle
    # blocked on the track is EN_ROUTE at speed zero, that is the "stuck" list below)
    # stuck: EN_ROUTE but speed ~0 for the last N snapshots
    stuck = rows("""SELECT v.vehicle_id, v.name, v.carrier, v.icon_type, l.name AS line_name, COUNT(*) n, MAX(vs.x) x, MAX(vs.y) y
                    FROM vehicle_state vs JOIN vehicle v ON v.vehicle_id=vs.vehicle_id AND v.game_id=?
                    LEFT JOIN line l ON l.game_id=? AND l.line_id=vs.line_id
                    WHERE vs.snapshot_id > ? - 15 AND vs.state='EN_ROUTE' AND vs.speed_ms < 0.3
                    GROUP BY v.vehicle_id HAVING n >= 10 ORDER BY n DESC LIMIT 15""", (gid, gid, sid))
    rng = _range(q)
    hist = _merged_series(
        gid, rng, _limit(q, 400),
        detail_sql="""SELECT s.snapshot_id, s.real_time, s.game_time_ms, s.year, s.month, s.day,
                      SUM(vs.state='EN_ROUTE') en_route, SUM(vs.state='AT_TERMINAL') at_terminal, SUM(vs.state='IN_DEPOT') in_depot,
                      SUM(vs.load) load, SUM(v.capacity) capacity, AVG(CASE WHEN vs.state='EN_ROUTE' THEN vs.speed_ms END) avg_speed, AVG(vs.maintenance) maint
                      FROM vehicle_state vs JOIN snapshot s USING(snapshot_id) JOIN vehicle v ON v.game_id=s.game_id AND v.vehicle_id=vs.vehicle_id
                      WHERE s.game_id=? AND s.real_time >= ?
                      GROUP BY s.snapshot_id ORDER BY s.snapshot_id DESC LIMIT ?""",
        agg_sql="""SELECT bucket, n, game_time_ms, year, month, day, en_route, at_terminal, in_depot, load, capacity, avg_speed, maint
                   FROM agg_fleet_min WHERE game_id=? AND bucket >= ? ORDER BY bucket""",
        detail=_fleet_detail(gid))
    caps = rows("""SELECT SUM(v.capacity) capacity FROM vehicle_state vs JOIN vehicle v ON v.vehicle_id=vs.vehicle_id AND v.game_id=? WHERE vs.snapshot_id=?""", (gid, sid))
    return {"by_carrier": by_carrier, "worn": worn, "idle": idle, "stuck": stuck, "history": hist, "capacity": caps[0]["capacity"] if caps else None, "range": rng}


def api_vehicle_history(q: dict) -> dict:
    vid = int(q["id"][0])
    gid = _gid()
    rng = _range(q)
    hist = _merged_series(
        gid, rng, _limit(q, 300),
        detail_sql="""SELECT s.real_time, s.game_time_ms, s.year, s.month, s.day, vs.state, vs.speed_ms, vs.load, vs.maintenance, vs.line_id, vs.stop_index
                      FROM vehicle_state vs JOIN snapshot s USING(snapshot_id) WHERE s.game_id=? AND s.real_time >= ? AND vs.vehicle_id=?
                      ORDER BY s.snapshot_id DESC LIMIT ?""",
        agg_sql="""SELECT bucket, n, game_time_ms, year, month, day, state, speed_ms, load, maintenance, line_id, stop_index
                   FROM agg_vehicle_min WHERE game_id=? AND bucket >= ? AND vehicle_id=? ORDER BY bucket""",
        extra=(vid,))
    v = one("SELECT v.*, vs.cargo, l.name AS line_name FROM vehicle v LEFT JOIN vehicle_state vs ON vs.vehicle_id=v.vehicle_id AND vs.snapshot_id=(SELECT MAX(snapshot_id) FROM vehicle_state x WHERE x.vehicle_id=v.vehicle_id) LEFT JOIN line l ON l.game_id=v.game_id AND l.line_id=vs.line_id WHERE v.game_id=? AND v.vehicle_id=?", (gid, vid))
    if v:
        _cargo_on_board(gid, [v])
    return {"vehicle": v, "history": hist}


def _cargo_on_board(gid: int, rows_: list[dict]) -> None:
    """Mod rev 8+ JSON columns {"<cargo id>": number} -> lists [{cargo_id, n, cargo, cargo_key}] sorted by n:
    vehicle_state.cargo = what is on board now, vehicle.capacities = what the vehicle can carry."""
    names = {c["cargo_id"]: c for c in rows("SELECT cargo_id, name, key FROM cargo_type WHERE game_id=?", (gid,))}
    for r in rows_:
        for col in ("cargo", "capacities"):
            if col not in r:
                continue
            raw = r.get(col)
            out = []
            if isinstance(raw, str) and raw:
                try:
                    for k, n in json.loads(raw).items():
                        ct = names.get(int(k), {})
                        out.append({"cargo_id": int(k), "n": n, "cargo": ct.get("name"), "cargo_key": ct.get("key")})
                except (ValueError, TypeError):
                    pass
            r[col] = sorted(out, key=lambda c: -c["n"])


def api_vehicles(q: dict) -> dict:
    gid = _gid()
    veh = rows(f"""SELECT v.vehicle_id, v.name, v.carrier, v.capacity, v.capacities, v.icon_type, v.model, v.model_key, v.parts, vs.*, l.name AS line_name, t.name AS town_name
                  FROM vehicle v JOIN vehicle_state vs ON vs.vehicle_id=v.vehicle_id
                  LEFT JOIN line l ON l.game_id=v.game_id AND l.line_id=vs.line_id
                  LEFT JOIN town t ON t.game_id=v.game_id AND t.town_id=vs.closest_town
                  WHERE v.game_id=? AND vs.snapshot_id=(SELECT MAX(x.snapshot_id) FROM vehicle_state x JOIN snapshot sx ON sx.snapshot_id=x.snapshot_id WHERE sx.game_id={int(gid)})
                  ORDER BY v.carrier, l.name, v.name""", (gid,))
    _cargo_on_board(gid, veh)
    return {"vehicles": veh}


def api_towns(q: dict) -> dict:
    gid = _gid()
    towns = rows("""SELECT t.town_id, t.name, t.x, t.y, ts.* FROM town t JOIN town_state ts ON ts.town_id=t.town_id
                    WHERE t.game_id=? AND ts.snapshot_id=(SELECT MAX(snapshot_id) FROM town_state x WHERE x.town_id=t.town_id)
                    ORDER BY (COALESCE(ts.cap_res,0)+COALESCE(ts.cap_com,0)+COALESCE(ts.cap_ind,0)) DESC""", (gid,))
    cargo = rows(f"""SELECT tc.town_id, tc.cargo_id, ct.name AS cargo, ct.key AS cargo_key, tc.stock, tc.capacity
                    FROM town_cargo tc LEFT JOIN cargo_type ct ON ct.game_id=? AND ct.cargo_id=tc.cargo_id
                    WHERE tc.snapshot_id=(SELECT MAX(x.snapshot_id) FROM town_cargo x JOIN snapshot sx ON sx.snapshot_id=x.snapshot_id WHERE sx.game_id={int(gid)})""", (gid,))
    cmap: dict[int, list] = {}
    for c in cargo:
        cmap.setdefault(c["town_id"], []).append(c)
    # "supplied / needed" of the town window (mod schema 3+), whole town only (land_use 0); per land use stays in the DB
    supply = rows(f"""SELECT town_id, cargo_id, v1, v2 FROM town_supply
                     WHERE land_use=0 AND snapshot_id=(SELECT MAX(x.snapshot_id) FROM town_supply x JOIN snapshot sx ON sx.snapshot_id=x.snapshot_id WHERE sx.game_id={int(gid)})""")
    smap: dict[tuple, dict] = {(s["town_id"], s["cargo_id"]): s for s in supply}
    for c in cargo:
        s = smap.get((c["town_id"], c["cargo_id"]))
        c["supplied"] = s["v1"] if s else None
        c["needed"] = s["v2"] if s else None
    top = rows(f"""SELECT tl.town_id, tl.line_id, l.name, tl.resident_unhappy, tl.resident_total, tl.nonresident_unhappy, tl.nonresident_total
                  FROM town_top_line tl LEFT JOIN line l ON l.game_id=? AND l.line_id=tl.line_id
                  WHERE tl.snapshot_id=(SELECT MAX(x.snapshot_id) FROM town_top_line x JOIN snapshot sx ON sx.snapshot_id=x.snapshot_id WHERE sx.game_id={int(gid)})""", (gid,))
    tmap: dict[int, list] = {}
    for t in top:
        tmap.setdefault(t["town_id"], []).append(t)
    # the headquarters is exported as a position only (no town id): flag the town whose centre is nearest to it
    hq = one("""SELECT c.hq_x AS x, c.hq_y AS y FROM company c JOIN snapshot s USING(snapshot_id)
                WHERE s.game_id=? AND c.hq_x IS NOT NULL ORDER BY s.snapshot_id DESC LIMIT 1""", (gid,))
    hq_town = None
    if hq:
        near = [t for t in towns if t.get("x") is not None and t.get("y") is not None]
        if near:
            hq_town = min(near, key=lambda t: (t["x"] - hq["x"]) ** 2 + (t["y"] - hq["y"]) ** 2)["town_id"]
    # stations in the town where at least one line calls: the game's own "stations" figure counts every station
    # built, including the ones nothing stops at, so it cannot say whether the town is served
    served = rows(f"""SELECT s.town_id, COUNT(*) AS n FROM station s JOIN station_state ss ON ss.station_id=s.station_id
                     WHERE s.game_id={int(gid)}{_alive("station", "s")} AND ss.lines>0 AND ss.snapshot_id=(SELECT MAX(x.snapshot_id) FROM station_state x WHERE x.station_id=s.station_id)
                     GROUP BY s.town_id""")
    served_map = {s["town_id"]: s["n"] for s in served}
    for t in towns:
        t["cargo"] = cmap.get(t["town_id"], [])
        t["top_lines"] = tmap.get(t["town_id"], [])
        t["has_hq"] = t["town_id"] == hq_town
        t["stations_served"] = served_map.get(t["town_id"], 0)
    return {"towns": towns}


def api_town_history(q: dict) -> dict:
    tid = int(q["id"][0])
    gid = _gid()
    hist = rows("""SELECT s.real_time, s.game_time_ms, s.year, s.month, s.day, ts.cap_res, ts.cap_com, ts.cap_ind, ts.used_res, ts.used_com, ts.used_ind,
                   ts.hap_inside_unhappy, ts.hap_inside_total, ts.line_usage, ts.noise_db, ts.traffic_speed
                   FROM town_state ts JOIN snapshot s USING(snapshot_id) WHERE s.game_id=? AND s.real_time >= ? AND ts.town_id=? ORDER BY s.snapshot_id DESC LIMIT ?""", (gid, _since_iso(q), tid, _limit(q, 300)))
    hist.reverse()
    _stamp(hist)
    return {"history": hist}


def api_industries(q: dict) -> dict:
    gid = _gid()
    inds = rows(f"""SELECT i.industry_id, i.name, i.construction, i.max_level, i.x, i.y, st.* FROM industry i
                   JOIN industry_state st ON st.industry_id=i.industry_id
                   WHERE i.game_id=?{_alive("industry", "i")}{_not_wh("i")} AND st.snapshot_id=(SELECT MAX(snapshot_id) FROM industry_state x WHERE x.industry_id=i.industry_id)
                   ORDER BY i.name""", (gid,))
    cargo = rows(f"""SELECT ic.*, ct.name AS cargo, ct.key AS cargo_key FROM industry_cargo ic LEFT JOIN cargo_type ct ON ct.game_id=? AND ct.cargo_id=ic.cargo_id
                    WHERE ic.snapshot_id=(SELECT MAX(x.snapshot_id) FROM industry_cargo x JOIN snapshot sx ON sx.snapshot_id=x.snapshot_id WHERE sx.game_id={int(gid)})""", (gid,))
    cmap: dict[int, list] = {}
    for c in cargo:
        cmap.setdefault(c["industry_id"], []).append(c)
    names = {c["cargo_id"]: (c["name"], c["key"]) for c in rows("SELECT cargo_id, name, key FROM cargo_type WHERE game_id=?", (gid,))}
    for i in inds:
        i["cargo"] = cmap.get(i["industry_id"], [])
        # boosters (JSON from the mod): name the cargo each cargo booster needs
        try:
            bl = json.loads(i.get("boosters") or "null")
        except ValueError:
            bl = None
        if isinstance(bl, list):
            for bo in bl:
                for n in bo.get("needs") or []:
                    nm = names.get(n.get("cargo_type"))
                    if nm:
                        n["cargo"], n["cargo_key"] = nm
        i["boosters"] = bl
    return {"industries": inds}



def api_supply_chain(q: dict) -> dict:
    """Rank the first possible receivers for every output of producer-only industries.
    The initial network plan uses straight-line map distance: a new save may not have any rail network yet.
    Later stages can replace this with actual buildable rail-route distance and capacity-aware fallback routing."""
    _perf_start = time.perf_counter()
    _perf_last = _perf_start
    _perf_stages: list[dict] = []

    def _perf_mark(name: str) -> None:
        nonlocal _perf_last
        _now = time.perf_counter()
        _perf_stages.append({"stage": name, "ms": round((_now - _perf_last) * 1000, 1)})
        _perf_last = _now

    gid = _gid()
    cargo_sid = one("""SELECT MAX(x.snapshot_id) sid FROM industry_cargo x
                       JOIN snapshot sx USING(snapshot_id) WHERE sx.game_id=?""", (gid,))
    if not cargo_sid or not cargo_sid["sid"]:
        return {"chains": [], "summary": {"producers": 0, "outputs": 0, "destinations": 0}}

    cargo_rows = rows(f"""SELECT i.industry_id, i.name, i.x, i.y, ic.cargo_id, ic.direction,
                                ic.produced_year, ic.max_prod_year, ic.shipped_year, ic.stock, ic.capacity,
                                ic.consumed_year, ic.max_cons_year, ic.delivered_year
                         FROM industry i JOIN industry_cargo ic ON ic.industry_id=i.industry_id
                         WHERE i.game_id=?{_alive("industry", "i")}{_not_wh("i")}
                           AND ic.snapshot_id=? AND i.x IS NOT NULL AND i.y IS NOT NULL""",
                      (gid, cargo_sid["sid"]))

    by_industry: dict[int, list] = {}
    for row in cargo_rows:
        by_industry.setdefault(row["industry_id"], []).append(row)

    town_supply_sid = one(f"""SELECT MAX(x.snapshot_id) sid FROM town_supply x
                                JOIN snapshot sx USING(snapshot_id) WHERE sx.game_id={int(gid)}""")
    town_supply_snapshot_id = town_supply_sid["sid"] if town_supply_sid else None
    town_supply = rows("""SELECT ts.town_id, ts.cargo_id, ts.v1 AS supplied, ts.v2 AS needed,
                                 t.name, t.x, t.y,
                                 typeof(ts.town_id) AS town_id_sql_type,
                                 typeof(ts.cargo_id) AS cargo_id_sql_type
                          FROM town_supply ts JOIN town t ON t.game_id=? AND t.town_id=ts.town_id
                          WHERE ts.land_use=0 AND ts.snapshot_id=?
                            AND t.x IS NOT NULL AND t.y IS NOT NULL""",
                       (gid, town_supply_snapshot_id))
    # Diagnostic probe deliberately does not join the town table: this distinguishes
    # a missing supply record from a town/game/coordinate join problem.
    town_probe = rows("""SELECT ts.town_id, ts.cargo_id, ts.land_use, ts.v1 AS supplied,
                                ts.v2 AS needed, ts.snapshot_id,
                                typeof(ts.town_id) AS town_id_sql_type,
                                typeof(ts.cargo_id) AS cargo_id_sql_type
                         FROM town_supply ts
                         WHERE ts.snapshot_id=? AND ts.town_id=189457 AND ts.cargo_id=9
                         ORDER BY ts.land_use""", (town_supply_snapshot_id,))
    town_probe_joined = rows("""SELECT ts.town_id, ts.cargo_id, t.game_id AS town_game_id,
                                       t.name, t.x, t.y
                                FROM town_supply ts JOIN town t
                                  ON t.game_id=? AND t.town_id=ts.town_id
                                WHERE ts.snapshot_id=? AND ts.land_use=0
                                  AND ts.town_id=189457 AND ts.cargo_id=9""",
                             (gid, town_supply_snapshot_id))
    town_stock = rows(f"""SELECT town_id, cargo_id, stock, capacity FROM town_cargo
                          WHERE snapshot_id=(SELECT MAX(x.snapshot_id) FROM town_cargo x
                            JOIN snapshot sx USING(snapshot_id) WHERE sx.game_id={int(gid)})""")
    town_stock_map = {(r["town_id"], r["cargo_id"]): r for r in town_stock}
    _perf_mark("initial database reads")

    # Cargo booster needs are immediate stock targets, not annual consumption.
    # Read them from the same snapshot as industry_cargo and reserve the missing
    # quantity before allocating any remaining production to Export Hubs.
    booster_receivers: dict[int, list] = {}
    booster_reserved_by_cargo: dict[int, float] = {}
    industry_state_rows = rows(
        "SELECT industry_id, boosters FROM industry_state WHERE snapshot_id=?",
        (cargo_sid["sid"],))
    industry_state_by_id = {int(r["industry_id"]): r for r in industry_state_rows}
    for industry_id, rows_for_industry in by_industry.items():
        state = industry_state_by_id.get(int(industry_id), {})
        try:
            booster_list = json.loads(state.get("boosters") or "null")
        except (TypeError, ValueError):
            booster_list = None
        if not isinstance(booster_list, list):
            continue
        industry_row = rows_for_industry[0]
        input_by_cargo = {
            int(r["cargo_id"]): r for r in rows_for_industry
            if r.get("direction") == "in"
        }
        for booster in booster_list:
            if not isinstance(booster, dict) or booster.get("kind") != "cargo":
                continue
            # Keep needs even when the booster is currently inactive: the
            # inactive state can itself be caused by the missing input cargo.
            for need_row in booster.get("needs") or []:
                if not isinstance(need_row, dict):
                    continue
                try:
                    cargo_id = int(need_row.get("cargo_type"))
                    needed = max(0.0, float(need_row.get("need") or 0))
                    have = max(0.0, float(need_row.get("have") or 0))
                except (TypeError, ValueError):
                    continue
                missing = max(0.0, needed - have)
                input_row = input_by_cargo.get(cargo_id)
                if missing <= 0 or input_row is None:
                    continue
                booster_reserved_by_cargo[cargo_id] = (
                    booster_reserved_by_cargo.get(cargo_id, 0.0) + missing)
                booster_receivers.setdefault(cargo_id, []).append({
                    "target_kind": "industry", "target_id": int(industry_id),
                    "target_name": industry_row["name"],
                    "target_x": industry_row["x"], "target_y": industry_row["y"],
                    "target_need": needed, "target_supplied": have,
                    "target_demand": missing, "target_stock": input_row.get("stock"),
                    "target_capacity": input_row.get("capacity"),
                    "is_booster_need": True,
                })

    industry_receivers: dict[int, list] = {}
    export_hubs_by_cargo: dict[int, list] = {}
    for rows_for_industry in by_industry.values():
        for r in rows_for_industry:
            if r["direction"] != "in":
                continue
            # Export Hub demand is a game-defined sink (often 200,000), not
            # domestic consumption. Keep it separate so it can only receive surplus.
            if "export hub" in str(r.get("name") or "").casefold():
                export_hubs_by_cargo.setdefault(int(r["cargo_id"]), []).append(r)
                continue
            # Normalize cargo IDs: collector/database versions may expose them
            # with different SQLite types (e.g. INTEGER vs TEXT).
            industry_receivers.setdefault(int(r["cargo_id"]), []).append(r)

    town_receivers: dict[int, list] = {}
    for r in town_supply:
        needed = float(r["needed"] or 0)
        supplied = float(r["supplied"] or 0)
        if needed > supplied:
            cargo_id = int(r["cargo_id"])
            stock = town_stock_map.get((r["town_id"], r["cargo_id"]), {})
            town_receivers.setdefault(cargo_id, []).append({
                "target_kind": "town", "target_id": r["town_id"], "target_name": r["name"],
                "target_x": r["x"], "target_y": r["y"], "target_need": needed,
                "target_supplied": supplied, "target_demand": max(0.0, needed - supplied),
                "target_stock": stock.get("stock"), "target_capacity": stock.get("capacity"),
            })

    # Export is a residual outlet only. Compare maximum annual production with
    # the complete domestic annual demand (industries + towns), not with the
    # remaining unmet demand and never with the Export Hub's artificial demand.
    # cargo_rows excludes warehouses, so port-buffer copies cannot double-count
    # the production of their upstream industries.
    total_production_by_cargo: dict[int, float] = {}
    domestic_demand_by_cargo: dict[int, float] = {}
    producer_outputs_by_cargo: dict[int, list[dict]] = {}
    for industry_id, rows_for_industry in by_industry.items():
        is_export_hub = any("export hub" in str(x.get("name") or "").casefold()
                            for x in rows_for_industry)
        for item in rows_for_industry:
            cargo_id = int(item["cargo_id"])
            if item.get("direction") == "out":
                produced = float(item.get("produced_year") or 0)
                maximum = float(item.get("max_prod_year") or 0)
                if produced > 0 and maximum > 0:
                    total_production_by_cargo[cargo_id] = (
                        total_production_by_cargo.get(cargo_id, 0.0) + maximum)
                    producer_outputs_by_cargo.setdefault(cargo_id, []).append({
                        "industry_id": int(industry_id), "max_prod_year": maximum})
            elif item.get("direction") == "in" and not is_export_hub:
                domestic_demand_by_cargo[cargo_id] = (
                    domestic_demand_by_cargo.get(cargo_id, 0.0)
                    + max(0.0, float(item.get("max_cons_year") or 0)))
    for town in town_supply:
        cargo_id = int(town["cargo_id"])
        domestic_demand_by_cargo[cargo_id] = (
            domestic_demand_by_cargo.get(cargo_id, 0.0)
            + max(0.0, float(town.get("needed") or 0)))

    export_allocations: dict[tuple[int, int], float] = {}
    for cargo_id, hubs in export_hubs_by_cargo.items():
        # Booster needs are point-in-time stock top-ups, not annual
        # consumption. Reserve them once from exportable output so the same
        # production is not simultaneously promised to farms and Export Hubs.
        surplus = max(0.0, total_production_by_cargo.get(cargo_id, 0.0)
                      - domestic_demand_by_cargo.get(cargo_id, 0.0)
                      - booster_reserved_by_cargo.get(cargo_id, 0.0))
        if surplus <= 0 or not hubs:
            continue
        remaining = surplus
        # Allocate the surplus once across real producers. A producer can only
        # contribute its own maximum output, so multiple hubs cannot duplicate it.
        for producer in sorted(producer_outputs_by_cargo.get(cargo_id, []),
                               key=lambda x: x["industry_id"]):
            if remaining <= 0:
                break
            allocation = min(float(producer["max_prod_year"]), remaining)
            if allocation > 0:
                export_allocations[(producer["industry_id"], cargo_id)] = allocation
                remaining -= allocation

    cargo_names = {r["cargo_id"]: r["name"] for r in rows(
        "SELECT cargo_id, name FROM cargo_type WHERE game_id=?", (gid,))}
    cargo_class_by_id = {}
    for cargo_row in rows("SELECT cargo_id, cargo_classes FROM cargo_type WHERE game_id=?", (gid,)):
        try:
            cargo_class_by_id[int(cargo_row["cargo_id"])] = {
                str(x).upper() for x in json.loads(cargo_row.get("cargo_classes") or "[]")
                if str(x).strip()
            }
        except (TypeError, ValueError, AttributeError):
            cargo_class_by_id[int(cargo_row["cargo_id"])] = set()
    # Build a catalogue of purchasable rail models for the current game year.
    year_row = one("SELECT year FROM snapshot WHERE game_id=? ORDER BY snapshot_id DESC LIMIT 1", (gid,))
    game_year = year_row["year"] if year_row else None
    rail_models = rows("""SELECT model_id, key, name, carrier, category, year_from, year_to,
                                 top_speed, load_speed, length, power, effort, weight_empty, capacity, capacities,
                                 cargo_classes, cargo_classes_excluded
                          FROM vehicle_model
                          WHERE game_id=? AND carrier='RAIL'
                            AND category IN ('train', 'waggon')""", (gid,))
    eligible = []
    for model in rail_models:
        if game_year is not None:
            if model["year_from"] is not None and int(model["year_from"]) > int(game_year):
                continue
            if model["year_to"] is not None and int(model["year_to"]) < int(game_year):
                continue
        try:
            model["length"] = float(model["length"]) if model["length"] is not None else None
        except (TypeError, ValueError):
            model["length"] = None
        if not model["length"] or model["length"] <= 0:
            continue
        if model.get("category") == "waggon":
            try:
                caps = json.loads(model.get("capacities") or "{}")
                model["_cargo_caps"] = {str(k): int(v) for k, v in caps.items() if int(v) > 0}
            except (TypeError, ValueError, AttributeError):
                model["_cargo_caps"] = {}
            for field, target in (("cargo_classes", "_cargo_classes"),
                                  ("cargo_classes_excluded", "_cargo_classes_excluded")):
                try:
                    model[target] = {str(x).upper() for x in json.loads(model.get(field) or "[]") if str(x).strip()}
                except (TypeError, ValueError, AttributeError):
                    model[target] = set()
        eligible.append(model)

    locomotives = [m for m in eligible if m["category"] == "train"]
    wagons = [m for m in eligible if m["category"] == "waggon"]

    def recommend_consist(cargo_id: int, target_demand: float | None = None, cover_demand: bool = False) -> dict:
        """Recommend a consist sized to the receiver demand, while staying below 320 m.

        For mostly flat freight routes, prioritize sustained power, then top speed.
        Tractive effort is a tie-breaker. Wagon count is capped by the amount the
        receiver can use: do not add a wagon if its capacity would exceed demand.
        Source annual production is deliberately not used as this cap; it is a
        recurring annual flow, while the initial train must fit the receiver.
        """
        engines = sorted(locomotives, key=lambda m: (
            float(m.get("power") or 0), float(m.get("top_speed") or 0),
            float(m.get("effort") or 0)), reverse=True)
        # A chain serves one cargo type per consist. The per-cargo values in
        # capacities describe the split when the wagon carries multiple cargo
        # types at once; for a single-cargo train, use the wagon's full capacity.
        compatible = []
        cargo_classes = cargo_class_by_id.get(int(cargo_id), set())
        for model in wagons:
            cargo_capacity = int(model["_cargo_caps"].get(str(cargo_id), 0))
            if cargo_capacity <= 0:
                continue
            wagon_classes = model.get("_cargo_classes", set())
            excluded_classes = model.get("_cargo_classes_excluded", set())
            # Capacity only means the model can technically carry the cargo. Its
            # specialization must also match the cargo type; UNIVERSAL wagons are
            # accepted, while legacy models without class metadata remain eligible.
            if cargo_classes and wagon_classes and "UNIVERSAL" not in wagon_classes:
                if not cargo_classes.intersection(wagon_classes):
                    continue
            if cargo_classes and excluded_classes and cargo_classes.intersection(excluded_classes):
                continue
            try:
                total_capacity = int(model.get("capacity") or 0)
            except (TypeError, ValueError):
                total_capacity = 0
            model["_single_cargo_capacity"] = total_capacity if total_capacity > 0 else cargo_capacity
            compatible.append(model)
        if not engines or not compatible:
            return {"status": "unavailable",
                    "reason": "no_eligible_locomotive" if not engines else "no_compatible_wagon"}
        # Only consider the fastest compatible wagons. Among those, test each
        # model's integer wagon count and choose the capacity that best matches
        # receiver demand. This can prefer two smaller wagons over one larger one
        # (e.g. 2 x 56 = 112 is closer to 121 than 1 x 92).
        # Final speed is the primary criterion: discard every slower compatible wagon.
        fastest_speed = max(float(m.get("top_speed") or 0) for m in compatible)
        compatible = [m for m in compatible
                      if float(m.get("top_speed") or 0) == fastest_speed]

        # Loading/unloading speed is secondary, and only breaks ties between
        # wagons with the same top speed. If no value is available, retain the
        # fastest wagons and let the existing capacity/length optimization decide.
        known_load_speeds = [
            float(m["load_speed"]) for m in compatible
            if m.get("load_speed") is not None
        ]
        if known_load_speeds:
            fastest_load_speed = max(known_load_speeds)
            compatible = [
                m for m in compatible
                if m.get("load_speed") is not None
                and float(m["load_speed"]) == fastest_load_speed
            ]

        best = None
        for wagon_candidate in compatible:
            wagon_len = float(wagon_candidate["length"])
            # Select the strongest eligible locomotive that fits at least one wagon.
            engine_candidate = next((m for m in engines
                                     if float(m["length"]) + wagon_len < 320), None)
            if engine_candidate is None:
                continue
            max_count = int(math.floor((319.999 - float(engine_candidate["length"])) / wagon_len))
            capacity = int(wagon_candidate["_single_cargo_capacity"])
            if target_demand is not None and float(target_demand) > 0:
                demand = float(target_demand)
                if cover_demand:
                    # Active routes must be able to carry the whole amount produced
                    # during one round trip; round up rather than leaving production behind.
                    count = min(max_count, max(1, int(math.ceil(demand / capacity))))
                    total_capacity = count * capacity
                    score = (int(total_capacity >= demand), -max(0, total_capacity - demand), total_capacity, -count)
                else:
                    count = min(max_count, max(1, int(math.floor(demand / capacity))))
                    total_capacity = count * capacity
                    # Initial trains avoid exceeding the receiver's current demand.
                    score = (int(total_capacity <= demand),
                             min(total_capacity, demand),
                             -abs(demand - total_capacity),
                             -count)
            else:
                count = max_count
                total_capacity = count * capacity
                score = (0, total_capacity, capacity / wagon_len, -count)
            candidate = (score, wagon_candidate, engine_candidate, count, total_capacity)
            if best is None or candidate[0] > best[0]:
                best = candidate
        if best is None:
            return {"status": "unavailable", "reason": "no_wagon_fits_length"}
        _, wagon, engine, count, total_capacity = best
        wagon_capacity = int(wagon["_single_cargo_capacity"])
        total_length = float(engine["length"]) + count * float(wagon["length"])
        return {
            "status": "recommended", "year": game_year,
            "locomotive": {"model_id": engine["model_id"], "name": engine["name"],
                           "key": engine["key"], "length": engine["length"],
                           "top_speed": engine["top_speed"], "power": engine["power"],
                           "effort": engine["effort"]},
            "wagon": {"model_id": wagon["model_id"], "name": wagon["name"],
                      "key": wagon["key"], "length": wagon["length"],
                      "top_speed": wagon["top_speed"], "load_speed": wagon.get("load_speed"),
                      "capacity": wagon_capacity},
            "wagon_count": count, "total_length": round(total_length, 2),
            "total_capacity": total_capacity,
            "target_demand": target_demand,
            "demand_exceeded_by_minimum_wagon": bool(target_demand is not None and float(target_demand) > 0 and wagon_capacity > float(target_demand)),
            "consist_speed": min(float(engine.get("top_speed") or 0),
                                 float(wagon.get("top_speed") or 0)) or None,
            "length_limit": 320,
        }

    _perf_mark("indexes and rail model catalogue")

    # A rail line becomes an active supply route as soon as at least one rail vehicle is assigned.
    # Match the line's ordered stops to the source and receiver using station catchments/town IDs,
    # and verify that the line is configured for this cargo.
    active_lines = rows("""SELECT l.line_id, l.name, ls.max_frequency, ls.cargo_total
                          FROM line l JOIN line_state ls ON ls.line_id=l.line_id
                            AND ls.snapshot_id=(SELECT MAX(x.snapshot_id) FROM line_state x
                              JOIN snapshot sx USING(snapshot_id) WHERE x.line_id=l.line_id AND sx.game_id=l.game_id)
                          WHERE l.game_id=? AND l.gone IS NULL""", (gid,))
    active_vehicles = rows("""SELECT vs.line_id, v.vehicle_id, v.carrier, v.icon_type, v.model_key, v.parts, v.capacity, v.capacities
                              FROM vehicle_state vs JOIN vehicle v ON v.game_id=? AND v.vehicle_id=vs.vehicle_id
                              WHERE vs.snapshot_id=(SELECT MAX(x.snapshot_id) FROM vehicle_state x
                                JOIN snapshot sx USING(snapshot_id) WHERE sx.game_id=?)
                                AND vs.line_id IS NOT NULL""", (gid, gid))
    rail_vehicle_counts: dict[int, int] = {}
    for vehicle in active_vehicles:
        if str(vehicle.get("carrier") or "").upper() == "RAIL":
            rail_vehicle_counts[vehicle["line_id"]] = rail_vehicle_counts.get(vehicle["line_id"], 0) + 1
    active_line_map = {line["line_id"]: line for line in active_lines if rail_vehicle_counts.get(line["line_id"], 0) > 0}
    active_line_ids = set(active_line_map)
    # Vehicle-level capacity/cargo exports can be empty until the consist starts loading.
    # Reconstruct the physical consist from its parts (locomotive + wagon model keys).
    active_wagon_models = rows("""SELECT key, capacity, capacities
                                    FROM vehicle_model
                                    WHERE game_id=? AND carrier='RAIL' AND category='waggon'""", (gid,))
    wagon_model_by_key = {}
    for model in active_wagon_models:
        try:
            model_caps = json.loads(model.get("capacities") or "{}")
            model["_cargo_caps"] = {
                str(k): int(v) for k, v in model_caps.items() if int(v) > 0
            } if isinstance(model_caps, dict) else {}
        except (TypeError, ValueError, AttributeError):
            model["_cargo_caps"] = {}
        wagon_model_by_key[str(model.get("key") or "")] = model
    line_cargo_map: dict[int, dict[int, float]] = {}
    for vehicle in active_vehicles:
        lid = vehicle.get("line_id")
        if lid not in active_line_ids or str(vehicle.get("carrier") or "").upper() != "RAIL":
            continue
        by_cargo = line_cargo_map.setdefault(lid, {})
        parts = [part.strip() for part in str(vehicle.get("parts") or "").split(",") if part.strip()]
        parts_found = False
        for part in parts:
            model = wagon_model_by_key.get(part)
            if not model:
                continue
            try:
                model_capacity = float(model.get("capacity") or 0)
            except (TypeError, ValueError):
                model_capacity = 0.0
            for cargo_key, compatible_capacity in model.get("_cargo_caps", {}).items():
                try:
                    cargo_id = int(cargo_key)
                    cargo_capacity = model_capacity if model_capacity > 0 else float(compatible_capacity)
                except (TypeError, ValueError):
                    continue
                if cargo_capacity > 0:
                    by_cargo[cargo_id] = by_cargo.get(cargo_id, 0.0) + cargo_capacity
                    parts_found = True
        if parts_found:
            continue
        # Backward-compatible fallback for vehicle exports without a usable parts list.
        try:
            vehicle_caps = json.loads(vehicle.get("capacities") or "{}")
        except (TypeError, ValueError):
            vehicle_caps = {}
        try:
            vehicle_capacity = float(vehicle.get("capacity") or 0)
        except (TypeError, ValueError):
            vehicle_capacity = 0.0
        valid_caps = {}
        for key, value in (vehicle_caps.items() if isinstance(vehicle_caps, dict) else []):
            try:
                cargo_key, compatible_capacity = int(key), float(value)
            except (TypeError, ValueError):
                continue
            if compatible_capacity > 0:
                valid_caps[cargo_key] = compatible_capacity
        for cargo_key, compatible_capacity in valid_caps.items():
            by_cargo[cargo_key] = by_cargo.get(cargo_key, 0.0) + (
                vehicle_capacity if vehicle_capacity > 0 else compatible_capacity)
        if vehicle_capacity > 0:
            by_cargo[-1] = by_cargo.get(-1, 0.0) + vehicle_capacity
    line_stops = rows("""SELECT ls.line_id, ls.stop_index, ls.name AS stop_name, ls.no_load,
                                s.name AS station_name, s.town_id, s.catch
                         FROM line_stop ls JOIN station s ON s.game_id=?
                           AND (s.station_group=ls.station_group OR s.station_id=ls.station)
                         WHERE ls.game_id=? AND ls.gone IS NULL ORDER BY ls.line_id, ls.stop_index""", (gid, gid))
    stops_by_line: dict[int, list] = {}
    for stop in line_stops:
        try:
            catch = json.loads(stop.get("catch") or "[]")
        except (TypeError, ValueError):
            catch = []
        stock_ids = set()
        for item in (catch if isinstance(catch, list) else []):
            if isinstance(item, dict) and item.get("stock_list") is not None:
                try:
                    stock_ids.add(int(item["stock_list"]))
                except (TypeError, ValueError):
                    pass
        try:
            no_load = json.loads(stop.get("no_load") or "[]")
            no_load = {int(x) for x in no_load} if isinstance(no_load, list) else set()
        except (TypeError, ValueError):
            no_load = None
        stops_by_line.setdefault(stop["line_id"], []).append({
            "stop_index": stop["stop_index"], "town_id": stop.get("town_id"), "stock_ids": stock_ids,
            "no_load": no_load,
            "station_name": stop.get("station_name") or "", "stop_name": stop.get("stop_name") or ""})
    industry_stock = {r["industry_id"]: r.get("stock_list") for r in rows(
        "SELECT industry_id, stock_list FROM industry WHERE game_id=?", (gid,))}
    # Passenger reachability for industries:
    # 1) exact station catchment -> industry stock_list match on an active bus line;
    # 2) fallback: an active bus stop serves a town, and the industry name starts
    #    with that town's name (e.g. "Ajka Farm").
    bus_line_ids = {
        int(v["line_id"]) for v in active_vehicles
        if v.get("line_id") is not None
        and str(v.get("carrier") or "").upper() == "ROAD"
        and str(v.get("icon_type") or "").casefold() == "bus"
    }
    industry_names = {
        int(r["industry_id"]): " ".join(str(r.get("name") or "").casefold().split())
        for r in cargo_rows
    }
    bus_served_town_ids = {
        int(stop["town_id"])
        for line_id in bus_line_ids
        for stop in stops_by_line.get(line_id, [])
        if stop.get("town_id") is not None
    }
    town_names_by_id = {
        int(r["town_id"]): " ".join(str(r.get("name") or "").casefold().split())
        for r in rows("SELECT town_id, name FROM town WHERE game_id=?", (gid,))
        if r.get("town_id") is not None and r.get("name")
    }
    bus_served_town_names = {
        town_names_by_id[town_id]
        for town_id in bus_served_town_ids
        if town_id in town_names_by_id and town_names_by_id[town_id]
    }
    passenger_served_industry_ids: set[int] = set()
    for industry_id, stock_id in industry_stock.items():
        try:
            stock_id = int(stock_id) if stock_id is not None else None
        except (TypeError, ValueError):
            stock_id = None
        name = industry_names.get(int(industry_id), "")
        # Prefer the game's actual catchment relation. This is independent of
        # station/industry display names and uses the exported stock_list IDs.
        catchment_match = stock_id is not None and any(
            stock_id in stop.get("stock_ids", set())
            for line_id in bus_line_ids
            for stop in stops_by_line.get(line_id, [])
        )
        # Town-prefix fallback covers industries within a passenger-connected
        # town even when they are outside the bus stop's immediate catchment.
        town_match = any(name.startswith(town_name) for town_name in bus_served_town_names)
        if catchment_match or town_match:
            passenger_served_industry_ids.add(int(industry_id))

    # Keep only passenger-connected industry receivers and booster targets.
    # Export Hubs are stored separately and intentionally bypass this filter.
    for cargo_id, receivers in list(industry_receivers.items()):
        industry_receivers[cargo_id] = [
            r for r in receivers if int(r["industry_id"]) in passenger_served_industry_ids
        ]
        if not industry_receivers[cargo_id]:
            del industry_receivers[cargo_id]
    for cargo_id, receivers in list(booster_receivers.items()):
        booster_receivers[cargo_id] = [
            r for r in receivers if int(r["target_id"]) in passenger_served_industry_ids
        ]
        if not booster_receivers[cargo_id]:
            del booster_receivers[cargo_id]

    active_routes = []
    assigned_candidate_keys = set()

    def source_stop_positions(line_id: int, source_id: int, source_name: str | None = None) -> list[int]:
        """Return stop indices matching this physical pickup source."""
        stops = stops_by_line.get(line_id, [])
        source_stock = industry_stock.get(source_id)
        try:
            source_stock = int(source_stock) if source_stock is not None else None
        except (TypeError, ValueError):
            source_stock = None
        if source_name is None:
            source_name = next((r["name"] for r in cargo_rows if r["industry_id"] == source_id), "") or ""
        source_name_norm = str(source_name or "").casefold().strip()
        return [
            st["stop_index"] for st in stops
            if (source_stock is not None and source_stock in st["stock_ids"])
            or (source_name_norm and source_name_norm in
                (st["station_name"] + " " + st["stop_name"]).casefold())
        ]

    def line_allows_source_cargo(line_id: int, source_id: int, cargo_id: int,
                                 source_name: str | None = None) -> bool:
        """Use the pickup stop's no_load list as the authoritative cargo filter.

        This works before the train has loaded anything, when vehicle_state.cargo and
        the exported vehicle-level capacities can still be empty.
        """
        positions = set(source_stop_positions(line_id, source_id, source_name))
        if not positions:
            return False
        source_stops = [st for st in stops_by_line.get(line_id, [])
                        if st["stop_index"] in positions]
        if not source_stops:
            return False
        # An empty no_load list means all cargo types are allowed at that stop.
        # If the field is absent/unparseable, fall back to model compatibility.
        for stop in source_stops:
            blocked = stop.get("no_load")
            if blocked is None:
                continue
            if int(cargo_id) not in blocked:
                return True
        if any(st.get("no_load") is None for st in source_stops):
            compatible = line_cargo_map.get(line_id, {})
            cargo_keys = {key for key in compatible if key >= 0}
            return not cargo_keys or int(cargo_id) in cargo_keys
        return False

    def line_serves_candidate(line_id: int, source_id: int, candidate: dict) -> bool:
        stops = stops_by_line.get(line_id, [])
        source_positions = source_stop_positions(line_id, source_id)
        if not source_positions:
            return False
        if candidate.get("target_kind") == "town":
            target_name_norm = str(candidate.get("target_name") or "").casefold().strip()
            target_positions = [st["stop_index"] for st in stops
                                if (st.get("town_id") is not None and int(st["town_id"]) == int(candidate["target_id"]))
                                or (target_name_norm and target_name_norm in
                                    (st["station_name"] + " " + st["stop_name"]).casefold())]
        else:
            target_stock = industry_stock.get(candidate.get("target_id"))
            try:
                target_stock = int(target_stock) if target_stock is not None else None
            except (TypeError, ValueError):
                target_stock = None
            target_name_norm = str(candidate.get("target_name") or "").casefold().strip()
            target_positions = [
                st["stop_index"] for st in stops
                if (target_stock is not None and target_stock in st["stock_ids"])
                or (
                    candidate.get("is_export_hub")
                    and target_name_norm
                    and target_name_norm in
                        (st["station_name"] + " " + st["stop_name"]).casefold()
                )
            ]
        return any(a != b for a in source_positions for b in target_positions)

    # Vehicle history is immutable during one API request. Cache it per line so
    # every source/receiver candidate does not rescan the same snapshots.
    line_delivery_history_cache: dict[int, list] = {}

    def line_delivery_observed(line_id: int, cargo_id: int, candidate: dict) -> bool:
        """Detect a line-specific unload: onboard cargo decreases at the matched receiver stop.

        cargo_total is a cargo-quality sample count, not a delivery counter. Looking at
        the vehicle history avoids treating that field as proof of delivery.
        """
        stops = stops_by_line.get(line_id, [])
        if candidate.get("target_kind") == "town":
            # line_stop.stop_index is exported 1-based (Lua ipairs); vehicle_state.stop_index
            # follows the game's 0-based current-stop index. Convert before comparing.
            target_positions = {int(st["stop_index"]) - 1 for st in stops
                                if st.get("town_id") is not None and int(st["town_id"]) == int(candidate["target_id"])}
        else:
            target_stock = industry_stock.get(candidate.get("target_id"))
            try:
                target_stock = int(target_stock) if target_stock is not None else None
            except (TypeError, ValueError):
                target_stock = None
            # line_stop.stop_index is 1-based, vehicle_state.stop_index is 0-based.
            # Export Hub stops have no industry stock ID, so match their exported
            # station/stop name just as line_serves_candidate does.
            target_name_norm = str(candidate.get("target_name") or "").casefold().strip()
            target_positions = {int(st["stop_index"]) - 1 for st in stops
                                if (target_stock is not None and target_stock in st["stock_ids"])
                                or (candidate.get("is_export_hub") and target_name_norm
                                    and target_name_norm in
                                        (st["station_name"] + " " + st["stop_name"]).casefold())}
        if not target_positions:
            return False
        vehicle_ids = [v["vehicle_id"] for v in active_vehicles
                       if v.get("line_id") == line_id and str(v.get("carrier") or "").upper() == "RAIL"]
        if not vehicle_ids:
            return False
        history = line_delivery_history_cache.get(int(line_id))
        if history is None:
            placeholders = ",".join("?" for _ in vehicle_ids)
            history = rows(f"""SELECT vs.vehicle_id, vs.stop_index, vs.cargo, vs.snapshot_id,
                                      vs.state, vs.speed_ms
                               FROM vehicle_state vs JOIN snapshot s USING(snapshot_id)
                               WHERE s.game_id=? AND vs.vehicle_id IN ({placeholders})
                               ORDER BY vs.snapshot_id, vs.vehicle_id""", (gid, *vehicle_ids))
            line_delivery_history_cache[int(line_id)] = history
        # Treat the consist as one train: cargo may be distributed over several wagons.
        # A delivery is confirmed only after the whole consist is empty at the receiver,
        # and a later snapshot shows it has departed (moving, EN_ROUTE).
        cargo_key = str(int(cargo_id))
        by_snapshot: dict[int, list] = {}
        for state in history:
            by_snapshot.setdefault(int(state["snapshot_id"]), []).append(state)
        loaded_cargo_seen = False
        receiver_seen_after_loading = False
        empty_after_unload = False
        for snapshot_id in sorted(by_snapshot):
            states = by_snapshot[snapshot_id]
            # Do not interpret a partial vehicle snapshot as an empty train.
            if len({int(x["vehicle_id"]) for x in states}) != len(set(vehicle_ids)):
                continue
            total = 0.0
            for state in states:
                try:
                    cargo = json.loads(state.get("cargo") or "{}")
                    total += float(cargo.get(cargo_key, 0) or 0) if isinstance(cargo, dict) else 0.0
                except (TypeError, ValueError):
                    continue
            at_receiver = any(x.get("stop_index") in target_positions for x in states)

            # stop_index can advance as the train leaves a stop, while the cargo-zero
            # sample may only arrive in the next export cycle. Remember that the train
            # carried this cargo and subsequently visited the receiver; do not require
            # the zero-cargo sample itself to still have the receiver's stop_index.
            if total > 0:
                if empty_after_unload:
                    # A new load means the previous delivery/departure sequence ended.
                    receiver_seen_after_loading = False
                    empty_after_unload = False
                loaded_cargo_seen = True
                if at_receiver:
                    receiver_seen_after_loading = True
            elif loaded_cargo_seen and at_receiver:
                # Also covers a delivery that completed between two sampled snapshots.
                receiver_seen_after_loading = True

            if receiver_seen_after_loading and total <= 0:
                empty_after_unload = True
            if empty_after_unload and total <= 0 and any(
                    str(x.get("state") or "").upper() == "EN_ROUTE"
                    and float(x.get("speed_ms") or 0) > 0 for x in states):
                return True
        return False

    def make_active_route(source: dict, output: dict, candidate: dict, line: dict) -> dict:
        lid = line["line_id"]
        cargo_id = int(output["cargo_id"])
        cargo_capacity = line_cargo_map.get(lid, {})
        actual_capacity = float(cargo_capacity.get(cargo_id, cargo_capacity.get(-1, 0)) or 0)
        max_frequency = line.get("max_frequency")  # collector stores seconds between departures
        annual_source = float(output.get("max_prod_year") or 0)
        annual_target = float(candidate.get("target_need") or 0)
        annual_flow = min(v for v in (annual_source, annual_target) if v > 0) if annual_source > 0 and annual_target > 0 else max(annual_source, annual_target)
        required_per_turn = (annual_flow * float(max_frequency) / (GAME_YEAR_MS / 1000.0)
                             if max_frequency and float(max_frequency) > 0 else None)
        delivery_observed = line_delivery_observed(lid, cargo_id, candidate)
        adjustment = {"status": "waiting_for_first_delivery"}
        if delivery_observed and required_per_turn is not None and required_per_turn > 0 and actual_capacity > 0:
            # For industry receivers, a train must not unload more than the
            # receiver can currently store. Annual/round-trip demand alone is
            # not a safe consist-sizing limit when the receiver warehouse is
            # already partially full.
            sizing_limit = required_per_turn
            if candidate.get("target_kind") == "industry":
                try:
                    target_stock = max(0.0, float(candidate.get("target_stock")))
                    target_capacity = max(0.0, float(candidate.get("target_capacity")))
                    free_target_capacity = max(0.0, target_capacity - target_stock)
                    sizing_limit = min(required_per_turn, free_target_capacity)
                except (TypeError, ValueError):
                    # Missing receiver stock/capacity must not silently fall
                    # back to an uncapped consist recommendation.
                    free_target_capacity = None
                    sizing_limit = 0.0
            else:
                free_target_capacity = None

            suggested = (
                recommend_consist(int(output["cargo_id"]), sizing_limit, cover_demand=False)
                if sizing_limit > 0 else
                {"status": "unavailable", "reason": "receiver_has_no_free_capacity"}
            )
            suggested_capacity = float(suggested.get("total_capacity") or 0) if suggested.get("status") == "recommended" else 0
            if sizing_limit > 0 and actual_capacity < sizing_limit * 0.90 and suggested_capacity > actual_capacity * 1.10:
                adjustment = {"status": "increase", "reason": "capacity_below_roundtrip_production", "suggested_consist": suggested}
            elif sizing_limit > 0 and actual_capacity > sizing_limit * 1.50 and suggested_capacity > 0 and suggested_capacity < actual_capacity * 0.90:
                adjustment = {"status": "decrease", "reason": "capacity_exceeds_roundtrip_need", "suggested_consist": suggested}
            elif sizing_limit <= 0:
                adjustment = {"status": "ok", "reason": "receiver_has_no_free_capacity", "suggested_consist": suggested}
            else:
                adjustment = {"status": "ok", "suggested_consist": suggested}
        elif delivery_observed and (required_per_turn is None or actual_capacity <= 0):
            adjustment = {"status": "insufficient_data"}
        return {
            "line_id": lid, "line_name": line.get("name"), "vehicle_count": rail_vehicle_counts.get(lid, 0),
            "source_id": source["industry_id"], "source_name": source["name"],
            "cargo_id": output["cargo_id"], "cargo_name": cargo_names.get(output["cargo_id"], str(output["cargo_id"])),
            "target_kind": candidate["target_kind"], "target_id": candidate["target_id"], "target_name": candidate["target_name"],
            "max_frequency_s": max_frequency, "annual_flow": annual_flow,
            "required_per_turn": round(required_per_turn, 2) if required_per_turn is not None else None,
            "actual_capacity": round(actual_capacity, 2), "delivery_observed": delivery_observed,
            "delivery_detection": "vehicle_cargo_decreased_at_receiver_stop",
            "adjustment": adjustment,
        }

    chains = []
    output_count = 0
    destination_count = 0
    supply_chain_diagnostics = {
        "game_id": gid,
        "industry_cargo_snapshot_id": cargo_sid["sid"],
        "town_supply_snapshot_id": town_supply_snapshot_id,
        "town_supply_joined_rows": len(town_supply),
        "abasar_vegetable_raw_rows": town_probe,
        "abasar_vegetable_joined_rows": town_probe_joined,
        "town_receiver_counts_by_cargo": {
            str(k): len(v) for k, v in town_receivers.items()
        },
        "bus_vehicle_debug": [
            {
                "line_id": v.get("line_id"),
                "carrier": v.get("carrier"),
                "icon_type": v.get("icon_type"),
                "model_key": v.get("model_key"),
            }
            for v in active_vehicles
            if str(v.get("carrier") or "").upper() == "ROAD"
        ][:100],
        "bus_line_ids": sorted(bus_line_ids),
        "industry_count": len(industry_stock),
        "passenger_served_industry_count": len(passenger_served_industry_ids),
        "passenger_served_industries": [
            {"industry_id": int(iid), "name": industry_names.get(int(iid), ""),
             "stock_list": industry_stock.get(iid)}
            for iid in sorted(passenger_served_industry_ids)
        ][:100],
        "producer_output_count_before_passenger_filter": sum(
            1 for items in by_industry.values() for item in items
            if item.get("direction") == "out"
            and float(item.get("max_prod_year") or 0) > 0
        ),
        "producer_output_industry_count_before_passenger_filter": len({
            int(iid) for iid, items in by_industry.items()
            if any(item.get("direction") == "out"
                   and float(item.get("max_prod_year") or 0) > 0
                   for item in items)
        }),
    }
    for industry_id, items in by_industry.items():
        # An industry is a producer when it has an output cargo with positive annual
        # production capacity. Inputs do not disqualify it: farms, for example, may
        # consume fertilizer while producing their own cargo.
        outputs = [r for r in items
                   if r["direction"] == "out"
                   and float(r.get("max_prod_year") or 0) > 0]
        if not outputs or int(industry_id) not in passenger_served_industry_ids:
            continue
        source = items[0]
        for output in outputs:
            candidates = []
            cargo_id = int(output["cargo_id"])
            for target in industry_receivers.get(cargo_id, []):
                if target["industry_id"] == industry_id or target["x"] is None or target["y"] is None:
                    continue
                candidates.append({
                    "target_kind": "industry", "target_id": target["industry_id"],
                    "target_name": target["name"], "target_x": target["x"], "target_y": target["y"],
                    "target_need": target["max_cons_year"], "target_supplied": target["delivered_year"],
                    "target_demand": max(0, int(target["max_cons_year"] or 0) - int(target["delivered_year"] or 0)),
                    "target_stock": target["stock"], "target_capacity": target["capacity"],
                })
            # Cargo-booster inputs are explicit stock targets even though their
            # industry_cargo annual-consumption fields are NULL. Copy shared
            # receiver records before attaching source-specific fields.
            candidates.extend(
                dict(target) for target in booster_receivers.get(cargo_id, [])
                if int(target["target_id"]) != int(industry_id)
            )
            # Town receiver dictionaries are shared between producer chains; copy them before
            # attaching source-specific distance and priority fields.
            candidates.extend(dict(target) for target in town_receivers.get(cargo_id, []))

            # Keep all compatible hubs visible to active-route matching, but
            # allocate new export recommendations to only one nearest hub. The
            # allocation is global per cargo and cannot exceed genuine surplus.
            export_share = export_allocations.get((int(industry_id), cargo_id), 0.0)
            compatible_hubs = [
                hub for hub in export_hubs_by_cargo.get(cargo_id, [])
                if hub.get("x") is not None and hub.get("y") is not None
            ]
            if compatible_hubs:
                nearest_hub = min(compatible_hubs, key=lambda x: math.hypot(
                    float(x["x"]) - float(source["x"]),
                    float(x["y"]) - float(source["y"])))
                for hub in compatible_hubs:
                    hub_share = export_share if int(hub["industry_id"]) == int(nearest_hub["industry_id"]) else 0.0
                    candidates.append({
                        "target_kind": "industry", "target_id": hub["industry_id"],
                        "target_name": hub["name"], "target_x": hub["x"], "target_y": hub["y"],
                        "target_need": hub_share, "target_supplied": 0,
                        "target_demand": hub_share, "target_stock": hub.get("stock"),
                        "target_capacity": hub.get("capacity"), "is_export_hub": True,
                    })
            if industry_id == 64879 and cargo_id == 9:
                supply_chain_diagnostics["abasar_farm_vegetable"] = {
                    "output_cargo_id": output["cargo_id"],
                    "output_cargo_id_python_type": type(output["cargo_id"]).__name__,
                    "normalized_cargo_id": cargo_id,
                    "town_receiver_count_for_cargo": len(town_receivers.get(cargo_id, [])),
                    "candidate_count_before_sort": len(candidates),
                }
            for candidate in candidates:
                candidate["distance_m"] = math.hypot(
                    float(candidate["target_x"]) - float(source["x"]),
                    float(candidate["target_y"]) - float(source["y"]))
                if candidate["target_kind"] == "industry":
                    # An initial industry-bound train carries one stock transfer:
                    # never more than the source currently holds or the receiver
                    # can store in its currently free warehouse capacity.
                    try:
                        source_stock = max(0.0, float(output.get("stock")))
                        target_stock = max(0.0, float(candidate.get("target_stock")))
                        target_capacity = max(0.0, float(candidate.get("target_capacity")))
                    except (TypeError, ValueError):
                        source_stock = target_stock = target_capacity = None
                    if source_stock is None or target_stock is None or target_capacity is None:
                        candidate["initial_load"] = None
                        candidate["train_consist"] = {
                            "status": "unavailable", "reason": "stock_data_unavailable"}
                    else:
                        free_target_capacity = max(0.0, target_capacity - target_stock)
                        initial_load = min(
                            source_stock, free_target_capacity,
                            max(0.0, float(candidate.get("target_demand") or 0))
                            if candidate.get("is_export_hub") or candidate.get("is_booster_need")
                            else free_target_capacity)
                        candidate["initial_load"] = round(initial_load, 2)
                        candidate["train_consist"] = (
                            recommend_consist(cargo_id, initial_load)
                            if initial_load > 0 else
                            {"status": "unavailable", "reason": "no_transferable_stock"})
                else:
                    # City-bound trains also need enough cargo physically available
                    # at the producer to fill at least one wagon.
                    try:
                        source_stock = max(0.0, float(output.get("stock") or 0))
                        target_demand = max(0.0, float(candidate.get("target_demand") or 0))
                        initial_load = min(source_stock, target_demand)
                    except (TypeError, ValueError):
                        initial_load = 0.0
                    candidate["initial_load"] = round(initial_load, 2)
                    candidate["train_consist"] = (
                        recommend_consist(cargo_id, initial_load)
                        if initial_load > 0 else
                        {"status": "unavailable", "reason": "no_transferable_stock"})
            candidates.sort(key=lambda c: (c["distance_m"], c["target_kind"], c["target_name"] or ""))

            # Identify assigned routes before allocating the producer's remaining output.
            # An active route already reserves the annual flow it is expected to carry;
            # otherwise that same production can incorrectly be allocated again to a
            # farther town/industry as a parallel new-build recommendation.
            matched = []
            matched_keys = set()
            for line_id in active_line_ids:
                configured_cargos = line_cargo_map.get(line_id, {})
                # -1 is only a whole-consist capacity fallback when the vehicle export
                # has no per-cargo compatibility map; it must not be treated as a cargo ID.
                compatible_cargos = {key for key in configured_cargos if key >= 0}
                if compatible_cargos and int(cargo_id) not in compatible_cargos:
                    continue
                for candidate in candidates:
                    key = (industry_id, int(cargo_id), candidate["target_kind"], candidate["target_id"])
                    if key not in matched_keys and line_serves_candidate(line_id, industry_id, candidate):
                        matched.append((candidate, active_line_map[line_id]))
                        matched_keys.add(key)

            reserved_source_flow = 0.0
            # An already-running Export Hub route must be reviewed when domestic
            # demand appears or when the producer no longer has any exportable surplus.
            # Keep the route visible, but explicitly advise the player to stop it.
            has_unmet_domestic_demand = any(
                not target.get("is_export_hub")
                and max(0.0, float(target.get("target_demand") or 0)) > 0
                for target in candidates
            )
            producer_export_share = max(
                0.0, float(export_allocations.get((int(industry_id), int(cargo_id)), 0.0))
            )
            discontinued_export_line_ids: set[int] = set()
            for candidate, line in matched:
                route = make_active_route(source, output, candidate, line)
                if candidate.get("is_export_hub"):
                    if has_unmet_domestic_demand:
                        route["adjustment"] = {
                            "status": "discontinue_export",
                            "reason": "domestic_demand_available",
                        }
                    elif producer_export_share <= 0:
                        route["adjustment"] = {
                            "status": "discontinue_export",
                            "reason": "no_exportable_surplus",
                        }
                    if route["adjustment"].get("status") == "discontinue_export":
                        # This export route is being stopped; it must not reserve
                        # source stock against a newly available domestic receiver.
                        discontinued_export_line_ids.add(int(line["line_id"]))
                        # Do not show the producer's full output as an export flow
                        # when the route is specifically flagged for termination.
                        route["annual_flow"] = 0
                        route["required_per_turn"] = 0
                active_routes.append(route)
                reserved_source_flow += max(0.0, float(route.get("annual_flow") or 0))
                assigned_candidate_keys.add((industry_id, int(cargo_id), candidate["target_kind"], candidate["target_id"]))

            # Reserve one full consist capacity per active source/cargo line.
            # This prevents the same physical stock from being recommended to
            # another train while an existing train is already assigned to collect it.
            # Reserve every active compatible rail line that calls at this producer,
            # even if its destination is not among the current recommendation candidates.
            # This includes newly started trains already travelling to collect the cargo.
            reserved_line_ids = {
                int(line_id) for line_id in active_line_ids
                if line_id not in discontinued_export_line_ids
                and line_allows_source_cargo(line_id, industry_id, int(cargo_id))
            }
            reserved_source_stock = sum(
                max(0.0, float(
                    line_cargo_map.get(line_id, {}).get(
                        int(cargo_id), line_cargo_map.get(line_id, {}).get(-1, 0)
                    ) or 0
                ))
                for line_id in reserved_line_ids
            )
            available_source_stock = max(
                0.0, float(output.get("stock") or 0) - reserved_source_stock
            )
            for candidate in candidates:
                if (industry_id, int(cargo_id), candidate["target_kind"], candidate["target_id"]) in assigned_candidate_keys:
                    continue
                try:
                    if candidate["target_kind"] == "industry":
                        target_stock = max(0.0, float(candidate.get("target_stock") or 0))
                        target_capacity = max(0.0, float(candidate.get("target_capacity") or 0))
                        target_free = max(0.0, target_capacity - target_stock)
                        target_limit = (
                            max(0.0, float(candidate.get("target_demand") or 0))
                            if candidate.get("is_export_hub") or candidate.get("is_booster_need")
                            else target_free
                        )
                        initial_load = min(available_source_stock, target_free, target_limit)
                    else:
                        initial_load = min(
                            available_source_stock,
                            max(0.0, float(candidate.get("target_demand") or 0))
                        )
                except (TypeError, ValueError):
                    initial_load = 0.0
                candidate["initial_load"] = round(initial_load, 2)
                candidate["train_consist"] = (
                    recommend_consist(cargo_id, initial_load)
                    if initial_load > 0 else
                    {"status": "unavailable", "reason": "no_transferable_stock"}
                )

            # Export is strictly the last-resort outlet: do not even show a
            # new Export Hub recommendation while any domestic receiver for this
            # producer/cargo still lacks an active route. Booster receivers count
            # as domestic demand too. Existing active export routes were already
            # captured above and remain visible in active_routes.
            has_unserved_domestic = any(
                not candidate.get("is_export_hub")
                and max(0.0, float(candidate.get("target_demand") or 0)) > 0
                and (industry_id, int(cargo_id), candidate["target_kind"], candidate["target_id"])
                    not in assigned_candidate_keys
                for candidate in candidates
            )
            candidates = [
                candidate for candidate in candidates
                if (industry_id, int(cargo_id), candidate["target_kind"], candidate["target_id"])
                   not in assigned_candidate_keys
                and max(0.0, float(candidate.get("target_demand") or 0)) > 0
                and candidate.get("train_consist", {}).get("status") == "recommended"
                and float(candidate.get("initial_load") or 0) >=
                    float(candidate.get("train_consist", {}).get("wagon", {}).get("capacity") or float("inf"))
                and not (candidate.get("is_export_hub") and has_unserved_domestic)
            ]
            # Even after domestic routes are active, keep export below every
            # other destination in the displayed priority order.
            candidates.sort(key=lambda c: (
                bool(c.get("is_export_hub")), c["distance_m"],
                c["target_kind"], c["target_name"] or ""))
            for rank, candidate in enumerate(candidates, 1):
                candidate["priority"] = rank
                candidate["priority_kind"] = "primary" if rank == 1 else "fallback"
            chains.append({
                "source_id": industry_id, "source_name": source["name"],
                "source_x": source["x"], "source_y": source["y"],
                "cargo_id": output["cargo_id"], "cargo_name": cargo_names.get(output["cargo_id"], str(output["cargo_id"])),
                "produced_year": output["produced_year"], "max_prod_year": output["max_prod_year"],
                "shipped_year": output["shipped_year"], "source_stock": output["stock"],
                "source_capacity": output["capacity"], "candidates": candidates,
            })
            output_count += 1
            destination_count += len(candidates)

    # Port-to-rail sources: use only real ship-line connectivity, never map proximity.
    # A producer is associated with a port warehouse only when the same active ship
    # line has a stop catching that producer and another stop catching the warehouse,
    # and the line carries the producer's output cargo.
    ship_vehicle_rows = [
        v for v in active_vehicles
        if str(v.get("carrier") or "").upper() in ("WATER", "SHIP")
        or str(v.get("icon_type") or "").casefold() == "ship"
        or str(v.get("model_key") or "").casefold().startswith("ship/")
    ]
    ship_line_ids = {int(v["line_id"]) for v in ship_vehicle_rows if v.get("line_id") is not None}
    port_debug = {
        "active_vehicle_count": len(active_vehicles),
        "ship_vehicle_count": len(ship_vehicle_rows),
        "ship_vehicles": [{
            "vehicle_id": v.get("vehicle_id"), "line_id": v.get("line_id"),
            "carrier": v.get("carrier"), "icon_type": v.get("icon_type"),
            "model_key": v.get("model_key")
        } for v in ship_vehicle_rows[:20]],
        "ship_line_ids": sorted(ship_line_ids),
        "line_cargos": {},
        "line_stops": {},
        "warehouse_rows": [],
        "port_sources": [],
    }
    supply_chain_diagnostics["port_debug"] = port_debug
    # This index is also used by the later passenger/cargo route analysis,
    # even when the current game has no active ship lines.
    raw_stops_by_line: dict[int, list[dict]] = {}
    if ship_line_ids:
        placeholders = ",".join("?" for _ in ship_line_ids)
        ship_cargo_rows = rows(f"""SELECT lc.line_id, lc.cargo_id
                                   FROM line_capacity lc
                                   JOIN snapshot sx ON sx.snapshot_id=lc.snapshot_id
                                   WHERE sx.game_id=? AND lc.snapshot_id=(
                                     SELECT MAX(x.snapshot_id) FROM line_capacity x
                                     JOIN snapshot sy ON sy.snapshot_id=x.snapshot_id
                                     WHERE sy.game_id=sx.game_id AND x.line_id=lc.line_id)
                                     AND lc.line_id IN ({placeholders})""", (gid, *sorted(ship_line_ids)))
        ship_cargos: dict[int, set[int]] = {}
        for item in ship_cargo_rows:
            ship_cargos.setdefault(int(item["line_id"]), set()).add(int(item["cargo_id"]))
        port_debug["line_cargos"] = {str(k): sorted(v) for k, v in ship_cargos.items()}

        warehouse_rows = rows("""SELECT i.industry_id, i.name, i.stock_list, i.x, i.y,
                                        ic.cargo_id, ic.direction, ic.stock, ic.capacity
                                 FROM industry i JOIN industry_cargo ic ON ic.industry_id=i.industry_id
                                 WHERE i.game_id=? AND i.is_warehouse=1 AND i.gone IS NULL
                                   AND ic.snapshot_id=? AND ic.direction='out'""",
                              (gid, cargo_sid["sid"]))
        port_debug["warehouse_rows"] = [{
            "industry_id": w.get("industry_id"), "name": w.get("name"),
            "stock_list": w.get("stock_list"), "cargo_id": w.get("cargo_id"),
            "stock": w.get("stock"), "capacity": w.get("capacity")
        } for w in warehouse_rows[:30]]
        port_debug["line_stops"] = {
            str(line_id): [{
                "stop_index": st.get("stop_index"), "station_name": st.get("station_name"),
                "stop_name": st.get("stop_name"), "stock_ids": sorted(st.get("stock_ids") or [])
            } for st in stops_by_line.get(line_id, [])]
            for line_id in sorted(ship_line_ids)
        }
        # Keep raw stop references as well: the station join above can hide a stop
        # when station_group / station identifiers do not match the exported station row.
        raw_ship_stops = rows("""SELECT line_id, stop_index, station_group, station, name
                                 FROM line_stop WHERE game_id=? AND line_id IN (%s)
                                   AND gone IS NULL ORDER BY line_id, stop_index""" %
                               (",".join("?" for _ in ship_line_ids) or "NULL"),
                               (gid, *sorted(ship_line_ids)))
        port_debug["raw_line_stops"] = raw_ship_stops
        industry_meta = rows("""SELECT industry_id, name, stock_list, is_warehouse
                                FROM industry WHERE game_id=? AND gone IS NULL""", (gid,))
        catch_stock_ids = sorted({stock_id for stops in stops_by_line.values()
                                  for st in stops for stock_id in st.get("stock_ids", set())})
        catch_id_set = set(catch_stock_ids)
        port_debug["catch_stock_matches"] = [
            {"industry_id": r.get("industry_id"), "name": r.get("name"),
             "stock_list": r.get("stock_list"), "is_warehouse": r.get("is_warehouse")}
            for r in industry_meta if r.get("stock_list") is not None
            and int(r["stock_list"]) in catch_id_set
        ]
        port_debug["fish_producers"] = [{
            "industry_id": r.get("industry_id"), "name": r.get("name"),
            "stock_list": r.get("stock_list"), "cargo_id": r.get("cargo_id"),
            "direction": r.get("direction"), "produced_year": r.get("produced_year"),
            "max_prod_year": r.get("max_prod_year")
        } for r in cargo_rows if int(r.get("cargo_id") or -1) == 6
           and r.get("direction") == "out"
           and float(r.get("produced_year") or 0) > 0
           and float(r.get("max_prod_year") or 0) > 0]
        producers_by_stock: dict[int, list[dict]] = {}
        warehouses_by_stock: dict[int, list[dict]] = {}
        for meta in industry_meta:
            if meta.get("stock_list") is None:
                continue
            stock_id = int(meta["stock_list"])
            (warehouses_by_stock if meta.get("is_warehouse") else producers_by_stock).setdefault(stock_id, []).append(meta)

        # Some industry types (notably fish farms) export no stock_list at all.
        # Their ship stop is still exported with the exact industry name, so use
        # that identity as a fallback when the station/catchment join has no row.
        def normalize_stop_name(value) -> str:
            return " ".join(str(value or "").casefold().split())

        producers_by_name: dict[str, list[dict]] = {}
        for producer in cargo_rows:
            if (producer.get("direction") != "out"
                    or float(producer.get("produced_year") or 0) <= 0
                    or float(producer.get("max_prod_year") or 0) <= 0):
                continue
            producers_by_name.setdefault(normalize_stop_name(producer.get("name")), []).append(producer)

        for raw_stop in raw_ship_stops:
            raw_stops_by_line.setdefault(int(raw_stop["line_id"]), []).append(raw_stop)

        warehouse_cargo = {(int(w["industry_id"]), int(w["cargo_id"])): w for w in warehouse_rows}
        port_sources: dict[tuple[int, int], dict] = {}
        for line_id in ship_line_ids:
            # Any active water route can establish the physical producer-to-port
            # connection. Passenger lines carry cargo 0, so requiring their
            # line_capacity cargo IDs here would incorrectly discard them.
            stops = list(stops_by_line.get(line_id, []))
            raw_by_index = {
                int(raw_stop.get("stop_index") or 0): raw_stop
                for raw_stop in raw_stops_by_line.get(line_id, [])
            }
            known_indices = {int(st.get("stop_index") or 0) for st in stops}
            for raw_stop in raw_stops_by_line.get(line_id, []):
                idx = int(raw_stop.get("stop_index") or 0)
                if idx not in known_indices:
                    stops.append({
                        "stop_index": idx, "station_name": "",
                        "stop_name": raw_stop.get("name") or "", "stock_ids": set(),
                    })
            for stop in stops:
                raw_stop = raw_by_index.get(int(stop.get("stop_index") or 0), {})
                if not stop.get("stop_name") and raw_stop.get("name"):
                    stop["stop_name"] = raw_stop["name"]

            for port_stop in stops:
                for warehouse_stock in port_stop["stock_ids"]:
                    for warehouse in warehouses_by_stock.get(warehouse_stock, []):
                        warehouse_id = int(warehouse["industry_id"])
                        for producer_stop in stops:
                            if int(producer_stop.get("stop_index") or 0) == int(port_stop.get("stop_index") or 0):
                                continue
                            stop_producers = []
                            for producer_stock in producer_stop["stock_ids"]:
                                stop_producers.extend(producers_by_stock.get(producer_stock, []))
                            stop_name = normalize_stop_name(
                                producer_stop.get("station_name") or producer_stop.get("stop_name"))
                            stop_producers.extend(producers_by_name.get(stop_name, []))
                            for producer in stop_producers:
                                cargo_id = int(producer.get("cargo_id") or -1)
                                # Only associate cargo that this port warehouse
                                # actually supports; passenger capacity is never
                                # interpreted as cargo capacity or throughput.
                                wh_item = warehouse_cargo.get((warehouse_id, cargo_id))
                                if wh_item is None:
                                    continue
                                producer_id = int(producer["industry_id"])
                                if producer_id not in passenger_served_industry_ids:
                                    continue
                                key = (warehouse_id, cargo_id)
                                source = port_sources.setdefault(key, {
                                    "industry_id": warehouse_id,
                                    "name": warehouse.get("name") or f"#{warehouse_id}",
                                    "x": None, "y": None, "cargo_id": cargo_id,
                                    "stock": float(wh_item.get("stock") or 0),
                                    "capacity": wh_item.get("capacity"),
                                    "produced_year": 0.0, "max_prod_year": 0.0,
                                    "shipped_year": 0.0, "producer_ids": set(),
                                })
                                if producer_id in source["producer_ids"]:
                                    continue
                                output = next((r for r in by_industry.get(producer_id, [])
                                               if int(r["cargo_id"]) == cargo_id
                                               and r["direction"] == "out"
                                               and float(r.get("produced_year") or 0) > 0
                                               and float(r.get("max_prod_year") or 0) > 0), None)
                                if output is None:
                                    continue
                                source["producer_ids"].add(producer_id)
                                source["produced_year"] += float(output.get("produced_year") or 0)
                                source["max_prod_year"] += float(output.get("max_prod_year") or 0)
                                source["shipped_year"] += float(output.get("shipped_year") or 0)
                                # Warehouse coordinates are the actual rail source location.
                                source["x"] = next((r.get("x") for r in warehouse_rows
                                                    if int(r["industry_id"]) == warehouse_id), None)
                                source["y"] = next((r.get("y") for r in warehouse_rows
                                                    if int(r["industry_id"]) == warehouse_id), None)

        port_debug["port_sources"] = [{
            "warehouse_id": source.get("industry_id"), "warehouse_name": source.get("name"),
            "cargo_id": source.get("cargo_id"), "stock": source.get("stock"),
            "producer_ids": sorted(source.get("producer_ids") or [])
        } for source in port_sources.values()]
        port_debug["port_source_count"] = len(port_sources)

        _perf_mark("port source mapping")

    # Ship lines are active freight routes too. Match producer and receiver
        # catchments on different stops, using only cargo configured on that line.
        # A warehouse is a valid receiving endpoint; its onward rail route remains
        # a separate active route and is not inferred from proximity.
        ship_line_meta = {int(line["line_id"]): line for line in active_lines}
        ship_vehicle_counts: dict[int, int] = {}
        ship_vehicle_capacity: dict[int, float] = {}
        for vehicle in ship_vehicle_rows:
            if vehicle.get("line_id") is None:
                continue
            lid = int(vehicle["line_id"])
            ship_vehicle_counts[lid] = ship_vehicle_counts.get(lid, 0) + 1
            ship_vehicle_capacity[lid] = ship_vehicle_capacity.get(lid, 0.0) + float(vehicle.get("capacity") or 0)
        ship_capacity_model_rows = rows("""SELECT model_id, key, name, year_from, year_to, top_speed, capacities
                                             FROM vehicle_model WHERE game_id=? AND carrier='WATER'
                                               AND (category IS NULL OR category <> 'placeholders')""", (gid,))
        ship_year_row = one("SELECT year FROM snapshot WHERE snapshot_id=?", (cargo_sid["sid"],))
        ship_game_year = int(ship_year_row.get("year") or 0) if ship_year_row else 0
        ship_year_seconds = GAME_YEAR_MS / 1000.0
        cargo_by_id = {int(r["cargo_id"]): r for r in cargo_rows}
        cargo_keys = {int(r["cargo_id"]): str(r.get("key") or "").casefold()
                      for r in rows("SELECT cargo_id, key FROM cargo_type WHERE game_id=?", (gid,))}
        receiver_rows_by_cargo: dict[int, list[dict]] = {}
        for target in cargo_rows:
            if target.get("direction") == "in":
                receiver_rows_by_cargo.setdefault(int(target["cargo_id"]), []).append(target)
        warehouse_by_stock: dict[int, list[dict]] = {}
        industry_by_stock: dict[int, list[dict]] = {}
        for meta in industry_meta:
            if meta.get("stock_list") is None:
                continue
            stock_id = int(meta["stock_list"])
            (warehouse_by_stock if meta.get("is_warehouse") else industry_by_stock).setdefault(stock_id, []).append(meta)

        def stop_matches_industry(stop: dict, industry: dict) -> bool:
            stock_id = industry_stock.get(int(industry.get("industry_id") or -1))
            if stock_id is not None and int(stock_id) in (stop.get("stock_ids") or set()):
                return True
            name = normalize_stop_name(industry.get("name"))
            stop_name = normalize_stop_name(
                (stop.get("station_name") or "") + " " + (stop.get("stop_name") or ""))
            return bool(name and name in stop_name)

        ship_delivery_cache: dict[tuple[int, int, int], bool] = {}
        ship_delivery_history_cache: dict[int, list] = {}

        def ship_line_delivery_observed(line_id: int, cargo_id: int, target_stop_index: int) -> bool:
            cache_key = (int(line_id), int(cargo_id), int(target_stop_index))
            if cache_key in ship_delivery_cache:
                return ship_delivery_cache[cache_key]
            vehicle_ids = [int(v["vehicle_id"]) for v in ship_vehicle_rows
                           if int(v.get("line_id") or 0) == int(line_id)]
            if not vehicle_ids:
                ship_delivery_cache[cache_key] = False
                return False
            history = ship_delivery_history_cache.get(int(line_id))
            if history is None:
                placeholders = ",".join("?" for _ in vehicle_ids)
                history = rows(f"""SELECT vs.vehicle_id, vs.stop_index, vs.cargo, vs.snapshot_id
                                   FROM vehicle_state vs JOIN snapshot s USING(snapshot_id)
                                   WHERE s.game_id=? AND vs.vehicle_id IN ({placeholders})
                                   ORDER BY vs.vehicle_id, vs.snapshot_id""",
                               (gid, *vehicle_ids))
                ship_delivery_history_cache[int(line_id)] = history
            previous: dict[int, tuple[float, int | None]] = {}
            observed = False
            cargo_key = str(int(cargo_id))
            # line_stop indices are 1-based; vehicle_state.stop_index is 0-based.
            target_index_zero = int(target_stop_index) - 1
            for state in history:
                vehicle_id = int(state["vehicle_id"])
                try:
                    cargo_map = json.loads(state.get("cargo") or "{}")
                    amount = float(cargo_map.get(cargo_key, 0) or 0) if isinstance(cargo_map, dict) else 0.0
                except (TypeError, ValueError):
                    amount = 0.0
                try:
                    stop_index = int(state["stop_index"]) if state.get("stop_index") is not None else None
                except (TypeError, ValueError):
                    stop_index = None
                old = previous.get(vehicle_id)
                if old is not None:
                    old_amount, old_stop = old
                    if amount < old_amount and (
                        stop_index == target_index_zero or old_stop == target_index_zero
                    ):
                        observed = True
                        break
                previous[vehicle_id] = (amount, stop_index)
            ship_delivery_cache[cache_key] = observed
            return observed

        for line_id in sorted(ship_line_ids):
            carried = ship_cargos.get(line_id, set()) & {
                cid for cid, meta in cargo_by_id.items()
                if "fish" in cargo_keys.get(cid, "")
                or ("oil" in cargo_keys.get(cid, "") and "fuel" not in cargo_keys.get(cid, ""))
            }
            stops = [dict(st) for st in stops_by_line.get(line_id, [])]
            # Use the raw stop name even when the station join produced a row
            # with no useful name/catchment. Fish farms and some direct port
            # consumers have no stock_list, so their exact stop name is the
            # only reliable identity available.
            raw_by_index = {
                int(st.get("stop_index") or 0): st
                for st in raw_stops_by_line.get(line_id, [])
            }
            merged_stops = {}
            for st in stops:
                idx = int(st.get("stop_index") or 0)
                raw = raw_by_index.get(idx, {})
                if not st.get("stop_name") and raw.get("name"):
                    st["stop_name"] = raw["name"]
                merged_stops[idx] = st
            for idx, raw in raw_by_index.items():
                if idx not in merged_stops:
                    merged_stops[idx] = {
                        "stop_index": idx, "station_name": "",
                        "stop_name": raw.get("name") or "", "stock_ids": set(),
                        "town_id": None,
                    }
            stops = [merged_stops[idx] for idx in sorted(merged_stops)]
            if not carried or len(stops) < 2:
                continue
            for cargo_id in carried:
                producers = [r for r in cargo_rows
                             if int(r["industry_id"]) in passenger_served_industry_ids
                             and int(r["cargo_id"]) == cargo_id and r.get("direction") == "out"
                             and float(r.get("produced_year") or 0) > 0
                             and float(r.get("max_prod_year") or 0) > 0]
                receivers = [
                    r for r in receiver_rows_by_cargo.get(cargo_id, [])
                    if int(r["industry_id"]) in passenger_served_industry_ids
                    or "export hub" in str(r.get("name") or "").casefold()
                ]
                for source_stop in stops:
                    source_producers = [p for p in producers
                                        if stop_matches_industry(source_stop, p)]
                    if not source_producers:
                        continue
                    for target_stop in stops:
                        if int(target_stop.get("stop_index") or 0) == int(source_stop.get("stop_index") or 0):
                            continue
                        targets = []
                        # Warehouses receive the physical cargo at the port, even though
                        # they are not final consumers.
                        for stock_id in target_stop.get("stock_ids") or set():
                            targets.extend(
                                w for w in warehouse_by_stock.get(int(stock_id), [])
                                if (int(w["industry_id"]), cargo_id) in warehouse_cargo
                            )
                        targets.extend(t for t in receivers if stop_matches_industry(target_stop, t))
                        for town_id in ([target_stop.get("town_id")] if target_stop.get("town_id") is not None else []):
                            town = next((t for t in town_receivers.get(cargo_id, [])
                                         if int(t.get("target_id") or -1) == int(town_id)), None)
                            if town:
                                targets.append({"industry_id": town["target_id"], "name": town["target_name"],
                                                "is_warehouse": False, "_town": True})
                        for target in targets:
                            target_id = int(target.get("industry_id") or -1)
                            for producer in source_producers:
                                source_id = int(producer["industry_id"])
                                if source_id == target_id:
                                    continue
                                active_routes.append({
                                    "line_id": line_id,
                                    "line_name": ship_line_meta.get(line_id, {}).get("name"),
                                    "vehicle_count": ship_vehicle_counts.get(line_id, 0),
                                    "source_id": source_id,
                                    "source_name": producer.get("name"),
                                    "cargo_id": cargo_id,
                                    "cargo_name": cargo_names.get(cargo_id, str(cargo_id)),
                                    "target_kind": "town" if target.get("_town") else "industry",
                                    "target_id": target_id,
                                    "target_name": target.get("name"),
                                    "max_frequency_s": ship_line_meta.get(line_id, {}).get("max_frequency"),
                                    # A port warehouse is a buffer: size the upstream
                                    # ship leg from the producer's full maximum output,
                                    # not its current production or downstream demand.
                                    "annual_flow": (
                                        float(producer.get("max_prod_year") or 0)
                                        if target.get("is_warehouse")
                                        else (
                                            min(float(producer.get("produced_year") or 0)
                                                or float(producer.get("max_prod_year") or 0),
                                                float(target.get("max_cons_year") or 0)
                                                - float(target.get("delivered_year") or 0))
                                            if not target.get("_town")
                                            else float(producer.get("produced_year") or 0)
                                                 or float(producer.get("max_prod_year") or 0)
                                        )
                                    ),
                                    "required_per_turn": (
                                        float(producer.get("max_prod_year") or 0)
                                        * float(ship_line_meta.get(line_id, {}).get("max_frequency") or 0)
                                        / (GAME_YEAR_MS / 1000.0)
                                        if target.get("is_warehouse")
                                        and float(ship_line_meta.get(line_id, {}).get("max_frequency") or 0) > 0
                                        else None
                                    ),
                                    "actual_capacity": round(ship_vehicle_capacity.get(line_id, 0.0), 2),
                                    "delivery_observed": ship_line_delivery_observed(
                                        line_id, cargo_id, int(target_stop.get("stop_index") or 0)),
                                    # For producer-to-port ship legs, compare the whole
                                    # assigned fleet capacity with the required cargo
                                    # per line round trip. A completed delivery alone
                                    # does not prove that the fleet can carry max output.
                                    "adjustment": (
                                        (lambda required: (lambda best: {
                                            "status": (
                                                "increase" if (
                                                    ship_vehicle_capacity.get(line_id, 0.0)
                                                    / max(1, ship_vehicle_counts.get(line_id, 0))
                                                ) < required * 0.90
                                                and best is not None
                                                and best[2] > ship_vehicle_counts.get(line_id, 0)
                                                else (
                                                    "decrease" if (
                                                        ship_vehicle_capacity.get(line_id, 0.0)
                                                        / max(1, ship_vehicle_counts.get(line_id, 0))
                                                    ) > required * 1.50
                                                    and best is not None
                                                    and best[2] < ship_vehicle_counts.get(line_id, 0)
                                                    else "ok"
                                                )
                                            ),
                                            "required_capacity": round(required, 2),
                                            # required_capacity is cargo needed per departure;
                                            # compare it with one ship's capacity, not the fleet sum.
                                            "current_capacity": round(
                                                ship_vehicle_capacity.get(line_id, 0.0)
                                                / max(1, ship_vehicle_counts.get(line_id, 0)), 2
                                            ),
                                            "current_fleet_capacity": round(ship_vehicle_capacity.get(line_id, 0.0), 2),
                                            "vehicle_count": ship_vehicle_counts.get(line_id, 0),
                                            "suggested_ship": ({
                                                "status": "recommended",
                                                "model_name": best[1].get("name") or best[1].get("key"),
                                                "model_key": best[1].get("key"),
                                                "ship_count": best[2],
                                                "capacity_per_ship": round(best[3], 2),
                                                "total_capacity": round(best[2] * best[3], 2),
                                            } if best else None),
                                        })(
                                            min((
                                                # required is cargo needed per current departure.
                                                # Multiplying by the current fleet count recovers
                                                # the cargo accumulated over one full ship round trip.
                                                # Use this fleet-independent amount for fleet sizing,
                                                # or reducing the fleet doubles required and causes
                                                # a sell/buy oscillation.
                                                (max(1, int(math.ceil(
                                                    required * max(1, ship_vehicle_counts.get(line_id, 0)) / cap
                                                ))), model,
                                                 max(1, int(math.ceil(
                                                     required * max(1, ship_vehicle_counts.get(line_id, 0)) / cap
                                                 ))), cap)
                                                for model in ship_capacity_model_rows
                                                if (model.get("year_from") is None or int(model["year_from"]) <= ship_game_year)
                                                and (model.get("year_to") is None or int(model["year_to"]) >= ship_game_year)
                                                for caps in [json.loads(model.get("capacities") or "{}")]
                                                if isinstance(caps, dict)
                                                for cap in [float(caps.get(str(cargo_id)) or 0)]
                                                if cap > 0
                                            ), key=lambda x: (x[0], x[3], str(x[1].get("name") or "")), default=None)
                                        ))(float(producer.get("max_prod_year") or 0)
                                           * float(ship_line_meta.get(line_id, {}).get("max_frequency") or 0)
                                           / ship_year_seconds)
                                        if target.get("is_warehouse")
                                        and float(ship_line_meta.get(line_id, {}).get("max_frequency") or 0) > 0
                                        else (
                                            {"status": "ok"} if ship_line_delivery_observed(
                                                line_id, cargo_id, int(target_stop.get("stop_index") or 0))
                                            else {"status": "waiting_for_first_delivery"}
                                        )
                                    ),
                                    "transport_type": "SHIP",
                                })

        # Once an industry/cargo is represented by a connected port warehouse,
        # hide its direct producer chain: the rail source is the warehouse, not the
        # upstream fish farm/industry. Keep the aggregate producer figures on the
        # warehouse chain itself.
        port_mapped_producer_cargos = set()

        for (warehouse_id, cargo_id), port_source in port_sources.items():
            # A port warehouse can only dispatch cargo that is physically stored
            # there now. Do not create a rail recommendation from upstream annual
            # production when the port stock is empty.
            try:
                current_port_stock = max(0.0, float(port_source.get("stock") or 0))
            except (TypeError, ValueError):
                current_port_stock = 0.0
            if (not port_source["producer_ids"] or port_source["x"] is None
                    or port_source["y"] is None or current_port_stock <= 0):
                continue
            port_mapped_producer_cargos.update(
                (producer_id, cargo_id) for producer_id in port_source["producer_ids"])
            source = port_source
            candidates = []
            for target in industry_receivers.get(cargo_id, []):
                if int(target["industry_id"]) == warehouse_id or target["x"] is None or target["y"] is None:
                    continue
                candidates.append({
                    "target_kind": "industry", "target_id": target["industry_id"],
                    "target_name": target["name"], "target_x": target["x"], "target_y": target["y"],
                    "target_need": target["max_cons_year"], "target_supplied": target["delivered_year"],
                    "target_demand": max(0, int(target["max_cons_year"] or 0) - int(target["delivered_year"] or 0)),
                    "target_stock": target["stock"], "target_capacity": target["capacity"],
                })
            candidates.extend(dict(target) for target in town_receivers.get(cargo_id, []))
            for candidate in candidates:
                candidate["distance_m"] = math.hypot(
                    float(candidate["target_x"]) - float(source["x"]),
                    float(candidate["target_y"]) - float(source["y"]))
                try:
                    source_stock = max(0.0, float(source.get("stock") or 0))
                    # Only cargo physically present in the port warehouse can be
                    # loaded onto the train; upstream production is not port inventory.
                    source_available = source_stock
                    target_stock = max(0.0, float(candidate.get("target_stock") or 0))
                    target_capacity = max(0.0, float(candidate.get("target_capacity") or 0))
                    target_free = max(0.0, target_capacity - target_stock)
                    target_demand = max(0.0, float(candidate.get("target_demand") or 0))
                    initial_load = min(source_available, target_free, target_demand) if target_demand > 0 else min(source_available, target_free)
                except (TypeError, ValueError):
                    initial_load = None
                candidate["initial_load"] = round(initial_load, 2) if initial_load is not None else None
                candidate["train_consist"] = (
                    recommend_consist(cargo_id, initial_load)
                    if initial_load is not None and initial_load > 0 else
                    {"status": "unavailable", "reason": "no_transferable_stock"})
            candidates.sort(key=lambda c: (c["distance_m"], c["target_kind"], c["target_name"] or ""))

            matched = []
            matched_keys = set()
            for line_id in active_line_ids:
                configured_cargos = line_cargo_map.get(line_id, {})
                compatible_cargos = {key for key in configured_cargos if key >= 0}
                if compatible_cargos and cargo_id not in compatible_cargos:
                    continue
                for candidate in candidates:
                    key = (warehouse_id, cargo_id, candidate["target_kind"], candidate["target_id"])
                    if key not in matched_keys and line_serves_candidate(line_id, warehouse_id, candidate):
                        matched.append((candidate, active_line_map[line_id]))
                        matched_keys.add(key)
            for candidate, line in matched:
                active_routes.append(make_active_route(source, {
                    "cargo_id": cargo_id, "max_prod_year": source["max_prod_year"],
                }, candidate, line))
                assigned_candidate_keys.add((
                    warehouse_id, cargo_id, candidate["target_kind"], candidate["target_id"]))
            # Existing rail lines reserve their full cargo capacity at this
            # warehouse for the next pickup cycle, even while the train is away.
            # Reserve compatible rail lines stopping at this warehouse, regardless
            # of whether their destination matches a currently generated candidate.
            reserved_line_ids = {
                int(line_id) for line_id in active_line_ids
                if line_allows_source_cargo(line_id, warehouse_id, int(cargo_id), source.get("name"))
            }
            reserved_source_stock = sum(
                max(0.0, float(
                    line_cargo_map.get(line_id, {}).get(
                        int(cargo_id), line_cargo_map.get(line_id, {}).get(-1, 0)
                    ) or 0
                ))
                for line_id in reserved_line_ids
            )
            available_source_stock = max(0.0, current_port_stock - reserved_source_stock)
            for candidate in candidates:
                if (warehouse_id, cargo_id, candidate["target_kind"], candidate["target_id"]) in assigned_candidate_keys:
                    continue
                try:
                    target_stock = max(0.0, float(candidate.get("target_stock") or 0))
                    target_capacity = max(0.0, float(candidate.get("target_capacity") or 0))
                    target_free = max(0.0, target_capacity - target_stock)
                    target_demand = max(0.0, float(candidate.get("target_demand") or 0))
                    initial_load = min(available_source_stock, target_free, target_demand)
                except (TypeError, ValueError):
                    initial_load = 0.0
                candidate["initial_load"] = round(initial_load, 2)
                candidate["train_consist"] = (
                    recommend_consist(cargo_id, initial_load)
                    if initial_load > 0 else
                    {"status": "unavailable", "reason": "no_transferable_stock"}
                )
            candidates = [
                candidate for candidate in candidates
                if (warehouse_id, cargo_id, candidate["target_kind"], candidate["target_id"])
                   not in assigned_candidate_keys
                and max(0.0, float(candidate.get("target_demand") or 0)) > 0
                and candidate.get("train_consist", {}).get("status") == "recommended"
                and float(candidate.get("initial_load") or 0) >=
                    float(candidate.get("train_consist", {}).get("wagon", {}).get("capacity") or float("inf"))
            ]
            for rank, candidate in enumerate(candidates, 1):
                candidate["priority"] = rank
                candidate["priority_kind"] = "primary" if rank == 1 else "fallback"
            chains.append({
                "source_id": warehouse_id, "source_name": source["name"],
                "source_x": source["x"], "source_y": source["y"],
                "cargo_id": cargo_id, "cargo_name": cargo_names.get(cargo_id, str(cargo_id)),
                "produced_year": source["produced_year"], "max_prod_year": source["max_prod_year"],
                "shipped_year": source["shipped_year"], "source_stock": source["stock"],
                "source_capacity": source["capacity"], "candidates": candidates,
                "source_kind": "port_warehouse",
            })
            output_count += 1
            destination_count += len(candidates)

    # Suppress the upstream industry's ordinary chain only when a matching
    # connected port warehouse source was actually constructed.
    if "port_mapped_producer_cargos" in locals() and port_mapped_producer_cargos:
        chains = [
            chain for chain in chains
            if (int(chain["source_id"]), int(chain["cargo_id"])) not in port_mapped_producer_cargos
        ]

    _perf_mark("rail chains and active rail routes")

    # Cargo docks are physical transfer points even before a cargo ship line exists.
    # Passenger ship routes prove which cargo-capable stops are real ports and which
    # non-cargo stops are connected producers/receivers. Passenger capacity/load is
    # never mixed into cargo throughput.
    cargo_type_keys = {int(r["cargo_id"]): str(r.get("key") or "").casefold()
                       for r in rows("SELECT cargo_id, key FROM cargo_type WHERE game_id=?", (gid,))}
    ship_cargo_ids = {cid for cid, key in cargo_type_keys.items()
                      if key in {"fish", "crude_oil", "crudeoil", "oil"}
                      or "fish" in key or ("oil" in key and "fuel" not in key)}
    # Keep every cargo-capable station record for catchment resolution, but count
    # logical ports only when their station_group occurs on a recognized ship route.
    dock_rows = rows("""SELECT station_id, station_group, name, town_id, x, y, catch
                        FROM station WHERE game_id=? AND gone IS NULL AND is_cargo=1
                          AND station_group IS NOT NULL""", (gid,))
    industry_by_stock: dict[int, set[int]] = {}
    industry_names: dict[str, set[int]] = {}
    for meta in rows("""SELECT industry_id, name, stock_list FROM industry
                        WHERE game_id=? AND gone IS NULL""", (gid,)):
        # The exporter falls back to industry_id when stock_list is nil (common for
        # fish farms), so index both identifiers.
        industry_by_stock.setdefault(int(meta["industry_id"]), set()).add(int(meta["industry_id"]))
        if meta.get("stock_list") is not None:
            industry_by_stock.setdefault(int(meta["stock_list"]), set()).add(int(meta["industry_id"]))
        name_key = " ".join(str(meta.get("name") or "").casefold().split())
        if name_key:
            industry_names.setdefault(name_key, set()).add(int(meta["industry_id"]))

    # Passenger ship lines prove a water connection. Their ordered stops, headway
    # and route speed can be reused; their passenger capacity/load cannot.
    latest_line_state = rows("""SELECT ls.line_id, ls.max_frequency, ls.pax_total, ls.persons_on_line
                                FROM line_state ls JOIN snapshot sx USING(snapshot_id)
                                WHERE sx.game_id=? AND ls.snapshot_id=(
                                  SELECT MAX(x.snapshot_id) FROM line_state x
                                  JOIN snapshot sy USING(snapshot_id)
                                  WHERE sy.game_id=sx.game_id AND x.line_id=ls.line_id)""", (gid,))
    passenger_cargo_ids = {int(x["cargo_id"]) for x in rows(
        "SELECT cargo_id FROM cargo_type WHERE game_id=? AND lower(COALESCE(key,''))='passengers'", (gid,))}
    latest_capacity_rows = rows("""SELECT lc.line_id, lc.cargo_id FROM line_capacity lc
                                   JOIN snapshot sx USING(snapshot_id)
                                   WHERE sx.game_id=? AND lc.snapshot_id=(
                                     SELECT MAX(x.snapshot_id) FROM line_capacity x
                                     JOIN snapshot sy USING(snapshot_id)
                                     WHERE sy.game_id=sx.game_id AND x.line_id=lc.line_id)""", (gid,))
    pax_line_ids = {int(x["line_id"]) for x in latest_capacity_rows
                    if int(x["cargo_id"]) in passenger_cargo_ids}
    cargo_configured_ship_lines = {int(x["line_id"]) for x in latest_capacity_rows
                                   if int(x["cargo_id"]) not in passenger_cargo_ids}
    pax_line_ids -= cargo_configured_ship_lines
    ship_vehicles_by_line: dict[int, list] = {}
    for v in active_vehicles:
        if v.get("line_id") is None:
            continue
        if str(v.get("carrier") or "").upper() in ("WATER", "SHIP") or str(v.get("icon_type") or "").casefold() == "ship":
            ship_vehicles_by_line.setdefault(int(v["line_id"]), []).append(v)
    pax_line_ids &= set(ship_vehicles_by_line)
    pax_line_state = {int(x["line_id"]): x for x in latest_line_state if int(x["line_id"]) in pax_line_ids}

    # Index active cargo-ship routes once. The recommendation loop below checks
    # many producer/target pairs; querying line_capacity and line_stop for every
    # pair made this work grow with both route count and producer count.
    cargo_ship_routes_by_cargo: dict[int, list[tuple[int, set[int]]]] = {}
    cargo_groups_by_line: dict[int, set[int]] = {}
    for cargo_line_id, stops in raw_stops_by_line.items():
        cargo_groups_by_line[int(cargo_line_id)] = {
            int(stop["station_group"]) if stop.get("station_group") is not None else -1
            for stop in stops
        }
    for capacity_row in latest_capacity_rows:
        cargo_line_id = int(capacity_row["line_id"])
        cargo_id = int(capacity_row["cargo_id"])
        if (cargo_line_id in ship_vehicles_by_line
                and cargo_id not in passenger_cargo_ids):
            cargo_ship_routes_by_cargo.setdefault(cargo_id, []).append(
                (cargo_line_id, cargo_groups_by_line.get(cargo_line_id, set()))
            )

    # IMPORTANT: include ALL station rows at each line stop, not only is_cargo=1.
    # Fish-farm endpoints are commonly non-cargo stations and their catch can be
    # empty; exact station/industry name matching is the fallback in that case.
    ship_line_stops = rows("""SELECT ls.line_id, ls.stop_index, ls.name stop_name,
                                     ls.station_group, s.station_id, s.name station_name,
                                     s.town_id, s.x, s.y, s.catch, s.is_cargo
                              FROM line_stop ls LEFT JOIN station s ON s.game_id=ls.game_id
                                AND s.station_group=ls.station_group
                              WHERE ls.game_id=? AND ls.gone IS NULL
                              ORDER BY ls.line_id, ls.stop_index, s.station_id""", (gid,))
    grouped_ship_stops: dict[tuple[int, int, int], dict] = {}
    for stop in ship_line_stops:
        lid = int(stop["line_id"])
        if lid not in pax_line_ids:
            continue
        key = (lid, int(stop["stop_index"]), int(stop["station_group"]))
        merged = grouped_ship_stops.setdefault(key, {
            **stop, "industry_ids": set(), "station_names": [], "dock_names": [],
            "has_cargo_dock": False,
        })
        station_name = str(stop.get("station_name") or "")
        if station_name and station_name not in merged["station_names"]:
            merged["station_names"].append(station_name)
        if int(stop.get("is_cargo") or 0):
            merged["has_cargo_dock"] = True
            if station_name and station_name not in merged["dock_names"]:
                merged["dock_names"].append(station_name)
        try:
            catch = json.loads(stop.get("catch") or "[]")
        except (TypeError, ValueError):
            catch = []
        for entry in (catch if isinstance(catch, list) else []):
            if isinstance(entry, dict) and entry.get("stock_list") is not None:
                try:
                    merged["industry_ids"].update(industry_by_stock.get(int(entry["stock_list"]), set()))
                except (TypeError, ValueError):
                    pass

    stops_by_passenger_line: dict[int, list] = {}
    for (lid, _stop_index, _station_group), stop in grouped_ship_stops.items():
        # Resolve by exact normalized station name first, then line-stop name. This
        # covers endpoints whose station.catch is empty (e.g. fish farms).
        for candidate_name in [*stop["station_names"], stop.get("stop_name")]:
            name_key = " ".join(str(candidate_name or "").casefold().split())
            if name_key:
                stop["industry_ids"].update(industry_names.get(name_key, set()))
        stop["station_name"] = " / ".join(stop["dock_names"]) or (
            " / ".join(stop["station_names"]) or stop.get("stop_name"))
        stops_by_passenger_line.setdefault(lid, []).append(stop)
    # The station join can omit a line_stop row when its station-group
    # metadata is incomplete. The raw line_stop export is authoritative for the
    # ordered route itself, so restore any missing endpoints and resolve their
    # industries by exact stop name / cargo-dock catchment.
    dock_by_group: dict[int, list[dict]] = {}
    for dock in dock_rows:
        if dock.get("station_group") is not None:
            dock_by_group.setdefault(int(dock["station_group"]), []).append(dock)
    for lid in pax_line_ids:
        route_stops = stops_by_passenger_line.setdefault(lid, [])
        resolved_indices = {int(stop["stop_index"]) for stop in route_stops}
        for raw_stop in raw_stops_by_line.get(lid, []):
            stop_index = int(raw_stop.get("stop_index") or 0)
            if stop_index in resolved_indices:
                continue
            station_group = int(raw_stop.get("station_group") or -1)
            dock_matches = dock_by_group.get(station_group, [])
            industry_ids: set[int] = set()
            for dock in dock_matches:
                try:
                    catch = json.loads(dock.get("catch") or "[]")
                except (TypeError, ValueError):
                    catch = []
                for entry in (catch if isinstance(catch, list) else []):
                    if isinstance(entry, dict) and entry.get("stock_list") is not None:
                        try:
                            industry_ids.update(industry_by_stock.get(int(entry["stock_list"]), set()))
                        except (TypeError, ValueError):
                            pass
            raw_name = str(raw_stop.get("name") or "")
            name_key = " ".join(raw_name.casefold().split())
            if name_key:
                industry_ids.update(industry_names.get(name_key, set()))
            dock_names = [str(d.get("name")) for d in dock_matches if d.get("name")]
            route_stops.append({
                **raw_stop,
                "stop_index": stop_index,
                "station_group": station_group,
                "industry_ids": industry_ids,
                "station_names": dock_names or ([raw_name] if raw_name else []),
                "dock_names": dock_names,
                "has_cargo_dock": bool(dock_matches),
                "station_name": " / ".join(dock_names) or raw_name,
            })
            resolved_indices.add(stop_index)

    for route_stops in stops_by_passenger_line.values():
        route_stops.sort(key=lambda x: int(x["stop_index"]))

    # A producer connected by a passenger ship route to a cargo-capable port is
    # already water-connected. Do not recommend a direct rail source for it; rail
    # can later start from the port warehouse. Only route stops, not every cargo
    # station in the save, qualify as ports for this association.
    port_attached_producer_cargos: set[tuple[int, int]] = set()
    for route_stops in stops_by_passenger_line.values():
        if not any(stop["has_cargo_dock"] for stop in route_stops):
            continue
        for stop in route_stops:
            for iid in stop["industry_ids"]:
                for output in by_industry.get(iid, []):
                    if output.get("direction") == "out" and float(output.get("max_prod_year") or 0) > 0:
                        port_attached_producer_cargos.add((int(iid), int(output["cargo_id"])))

    ship_model_rows = rows("""SELECT model_id, key, name, year_from, year_to, top_speed, capacities
                              FROM vehicle_model WHERE game_id=? AND carrier='WATER'""", (gid,))
    passenger_route_names = {int(x["line_id"]): x.get("name") for x in rows(
        "SELECT line_id, name FROM line WHERE game_id=? AND gone IS NULL", (gid,))}
    ship_model_by_key = {str(m.get("key") or ""): m for m in ship_model_rows}
    ship_recommendations = []
    for line_id, route_stops in stops_by_passenger_line.items():
        if len(route_stops) < 2:
            continue
        line_state = pax_line_state.get(line_id) or {}
        headway = float(line_state.get("max_frequency") or 0)
        pax_ships = ship_vehicles_by_line.get(line_id, [])
        cycle_s = headway * len(pax_ships) if headway > 0 and pax_ships else 0.0
        speeds = [float(ship_model_by_key.get(str(v.get("model_key") or ""), {}).get("top_speed") or 0)
                  for v in pax_ships]
        current_speed = sum(x for x in speeds if x > 0) / len([x for x in speeds if x > 0]) if any(x > 0 for x in speeds) else 0.0
        for source_stop in route_stops:
            for producer_id in source_stop["industry_ids"]:
                for output in by_industry.get(producer_id, []):
                    cargo_id = int(output["cargo_id"])
                    if cargo_id not in ship_cargo_ids or output.get("direction") != "out":
                        continue
                    max_production = float(output.get("max_prod_year") or 0)
                    production = float(output.get("produced_year") or 0) or max_production
                    if production <= 0:
                        continue
                    for target_stop in route_stops:
                        if int(target_stop["stop_index"]) == int(source_stop["stop_index"]):
                            continue

                        # A cargo-capable dock with a matching warehouse is a valid
                        # transfer destination in its own right. Size the first leg
                        # for the producer's full maximum output: the port is a buffer,
                        # so neither its current free capacity nor current stock should
                        # throttle the ship service recommendation.
                        port_warehouses = []
                        if target_stop.get("has_cargo_dock"):
                            for target_id in target_stop["industry_ids"]:
                                wh = warehouse_cargo.get((int(target_id), cargo_id))
                                if wh is not None:
                                    port_warehouses.append(wh)
                        if port_warehouses:
                            receivers = [(wh.get("name"), max_production)
                                         for wh in port_warehouses if max_production > 0]
                            # The port is a buffer: the upstream ship leg must
                            # transport the producer's full maximum annual output.
                            # Downstream rail demand must not throttle this leg.
                            demand = max_production
                            flow = max_production
                            target_kind = "port_warehouse"
                        else:
                            receivers = []
                            for target_id in target_stop["industry_ids"]:
                                if target_id == producer_id:
                                    continue
                                target = next((x for x in by_industry.get(target_id, [])
                                               if int(x["cargo_id"]) == cargo_id and x.get("direction") == "in"), None)
                                if target:
                                    need = max(0.0, float(target.get("max_cons_year") or 0)
                                               - float(target.get("delivered_year") or 0))
                                    if need > 0:
                                        receivers.append((target.get("name"), need))
                            town_id = target_stop.get("town_id")
                            if town_id is not None:
                                town_matches = [x for x in town_receivers.get(cargo_id, [])
                                                if int(x.get("target_id") or 0) == int(town_id)]
                                receivers.extend((x.get("target_name"), float(x.get("target_demand") or 0))
                                                 for x in town_matches if float(x.get("target_demand") or 0) > 0)
                            demand = sum(x[1] for x in receivers)
                            flow = min(production, demand) if demand > 0 else 0
                            target_kind = "receiver"
                        if flow <= 0:
                            continue
                        # Do not duplicate an already configured cargo ship route between
                        # the same dock groups. Passenger lines remain separate services.
                        already_served = False
                        source_group = int(source_stop.get("station_group") or -1)
                        target_group = int(target_stop.get("station_group") or -1)
                        for cargo_line_id, cargo_groups in cargo_ship_routes_by_cargo.get(cargo_id, []):
                            if (cargo_line_id != line_id
                                    and source_group in cargo_groups
                                    and target_group in cargo_groups):
                                already_served = True
                                break
                        if already_served:
                            continue
                        best = None
                        for model in ship_model_rows:
                            if game_year is not None:
                                if model.get("year_from") is not None and int(model["year_from"]) > int(game_year):
                                    continue
                                if model.get("year_to") is not None and int(model["year_to"]) < int(game_year):
                                    continue
                            try:
                                caps = json.loads(model.get("capacities") or "{}")
                            except (TypeError, ValueError):
                                caps = {}
                            capacity = float(caps.get(str(cargo_id)) or 0) if isinstance(caps, dict) else 0
                            speed = float(model.get("top_speed") or 0)
                            if capacity <= 0 or speed <= 0 or cycle_s <= 0:
                                continue
                            candidate_cycle = cycle_s * (current_speed / speed) if current_speed > 0 else cycle_s
                            per_ship = capacity * (GAME_YEAR_MS / 1000.0) / candidate_cycle if candidate_cycle > 0 else 0
                            if per_ship <= 0:
                                continue
                            count = max(1, int(math.ceil(flow / per_ship)))
                            score = (count, count * per_ship - flow, -speed, -capacity)
                            if best is None or score < best[0]:
                                best = (score, model, capacity, speed, count, candidate_cycle)
                        ship_recommendations.append({
                            "line_id": line_id, "line_name": passenger_route_names.get(line_id) or f"#{line_id}",
                            "source_id": producer_id, "source_name": output.get("name"),
                            "cargo_id": cargo_id, "cargo_name": cargo_names.get(cargo_id, str(cargo_id)),
                            "target_name": " + ".join(dict.fromkeys(str(x[0]) for x in receivers if x[0])),
                            "flow_year": round(flow, 2),
                            "production_year": round(max_production if target_kind == "port_warehouse" else production, 2),
                            "demand_year": round(demand, 2), "target_kind": target_kind,
                            "source_dock": source_stop.get("station_name") or source_stop.get("stop_name"),
                            "target_dock": target_stop.get("station_name") or target_stop.get("stop_name"),
                            "route_line_id": line_id, "route_line_name": passenger_route_names.get(line_id) or f"#{line_id}",
                            "estimated_cycle_s": round(best[5], 1) if best else None,
                            "required_per_round_trip": round(
                                flow * best[5] / (GAME_YEAR_MS / 1000.0), 2
                            ) if best and best[5] > 0 else None,
                            "suggested_vehicle": best[1].get("name") if best else None,
                            "suggested_vehicle_count": best[4] if best else None,
                            "suggested_vehicle_capacity": best[2] if best else None,
                            "status": "ready" if best else "route_found_model_or_cycle_missing",
                        })

    # Port-attached producers are not direct rail sources. Their onward rail source
    # will be a port warehouse once a cargo service actually feeds one.
    if port_attached_producer_cargos:
        chains = [chain for chain in chains
                  if (int(chain["source_id"]), int(chain["cargo_id"])) not in port_attached_producer_cargos]

    chains.sort(key=lambda c: (c["source_name"] or "", c["cargo_name"] or ""))
    # Compact diagnostics make a missing route explainable without requiring a
    # database dump: distinguish dock/catch detection from passenger-line detection.
    route_dock_groups = {
        int(stop["station_group"])
        for route_stops in stops_by_passenger_line.values()
        for stop in route_stops if stop["has_cargo_dock"]
    }
    route_docks_by_group: dict[int, dict] = {}
    for dock in dock_rows:
        group_id = int(dock["station_group"])
        if group_id not in route_dock_groups:
            continue
        item = route_docks_by_group.setdefault(group_id, {
            "station_group": group_id, "names": [], "station_ids": [], "catch_stock_lists": set(),
        })
        item["station_ids"].append(int(dock["station_id"]))
        if dock.get("name") and dock["name"] not in item["names"]:
            item["names"].append(dock["name"])
        try:
            catch = json.loads(dock.get("catch") or "[]")
        except (TypeError, ValueError):
            catch = []
        for entry in (catch if isinstance(catch, list) else []):
            if isinstance(entry, dict) and entry.get("stock_list") is not None:
                try:
                    item["catch_stock_lists"].add(int(entry["stock_list"]))
                except (TypeError, ValueError):
                    pass
    ship_diagnostics = {
        "cargo_dock_count": len(route_dock_groups),
        "cargo_docks": [{
            "station_group": group_id, "station_ids": sorted(item["station_ids"]),
            "names": item["names"],
            "catch_stock_lists": sorted(item["catch_stock_lists"]),
        } for group_id, item in sorted(route_docks_by_group.items())],
        "port_attached_producer_cargos": [
            {"industry_id": iid, "cargo_id": cid} for iid, cid in sorted(port_attached_producer_cargos)
        ],
        "passenger_ship_lines": [{
            "line_id": lid, "name": passenger_route_names.get(lid),
            "ship_count": len(ship_vehicles_by_line.get(lid, [])),
            "stop_count": len(stops_by_passenger_line.get(lid, [])),
            "cargo_dock_stops": sum(1 for stop in stops_by_passenger_line.get(lid, []) if stop["has_cargo_dock"]),
            "stops": [{
                "stop_index": int(stop["stop_index"]),
                "station_group": int(stop["station_group"]),
                "name": stop.get("station_name"),
                "has_cargo_dock": bool(stop["has_cargo_dock"]),
                "industry_ids": sorted(int(iid) for iid in stop["industry_ids"]),
            } for stop in stops_by_passenger_line.get(lid, [])],
        } for lid in sorted(pax_line_ids)],
    }
    # Only unassigned routes remain in the potential-route list.
    _perf_mark("ship recommendations and diagnostics")
    _perf_total_ms = round((time.perf_counter() - _perf_start) * 1000, 1)
    return {"chains": chains, "active_routes": active_routes, "ship_recommendations": ship_recommendations, "summary": {
        "producers": len({c["source_id"] for c in chains}),
        "outputs": output_count, "destinations": destination_count,
        "active_routes": len(active_routes), "ship_recommendations": len(ship_recommendations),
    }, "diagnostics": supply_chain_diagnostics, "ship_diagnostics": ship_diagnostics,
        "performance": {
            "total_ms": _perf_total_ms,
            "stages": _perf_stages,
            "counts": {
                "cargo_rows": len(cargo_rows), "town_supply_rows": len(town_supply),
                "active_lines": len(active_lines), "active_vehicles": len(active_vehicles),
                "chains": len(chains), "active_routes": len(active_routes),
                "ship_recommendations": len(ship_recommendations),
            },
        }}


def api_industry_history(q: dict) -> dict:
    """State and per-cargo yearly figures of one industry over the range (slow export, one row per ~30 s)."""
    iid = int(q["id"][0])
    gid = _gid()
    since, limit = _since_iso(q), _limit(q, 300)
    hist = rows("""SELECT s.snapshot_id, s.real_time, s.game_time_ms, s.year, s.month, s.day, st.level, st.production_rating, st.producing, st.thrown_away, st.closure_time
                   FROM industry_state st JOIN snapshot s USING(snapshot_id)
                   WHERE s.game_id=? AND s.real_time >= ? AND st.industry_id=? ORDER BY s.snapshot_id DESC LIMIT ?""", (gid, since, iid, limit))
    hist.reverse()
    _stamp(hist)
    if not hist:
        return {"history": [], "cargo": []}
    # cargo rows only for the snapshots kept above (same window, same thinning-free limit)
    cargo = rows("""SELECT ic.snapshot_id, ic.cargo_id, ic.direction, ic.produced_year, ic.max_prod_year, ic.shipped_year,
                           ic.consumed_year, ic.max_cons_year, ic.delivered_year, ct.name AS cargo, ct.key AS cargo_key
                    FROM industry_cargo ic LEFT JOIN cargo_type ct ON ct.game_id=? AND ct.cargo_id=ic.cargo_id
                    WHERE ic.industry_id=? AND ic.snapshot_id BETWEEN ? AND ? ORDER BY ic.snapshot_id""",
                 (gid, iid, hist[0]["snapshot_id"], hist[-1]["snapshot_id"]))
    return {"history": hist, "cargo": cargo}


def api_stations(q: dict) -> dict:
    gid = _gid()
    # station.catch is added by the collector's migration (0.7.1): a database the collector has not opened yet
    # (dashboard started on an old copy, offline planning) has no such column; read NULL then, never fail
    has_catch = "catch" in {r["name"] for r in rows("PRAGMA table_info(station)")}
    st = rows(f"""SELECT s.station_id, s.name, s.is_cargo, s.is_pax, s.station_group, s.x, s.y, {"s.catch" if has_catch else "NULL AS catch"}, t.name AS town_name, ss.*
                 FROM station s JOIN station_state ss ON ss.station_id=s.station_id
                 LEFT JOIN town t ON t.game_id=s.game_id AND t.town_id=s.town_id
                 WHERE s.game_id=?{_alive("station", "s")} AND ss.snapshot_id=(SELECT MAX(snapshot_id) FROM station_state x WHERE x.station_id=s.station_id)
                 ORDER BY ss.used DESC""", (gid,))
    # catchables (mod rev 16+): the stock lists in reach of each station, resolved to the industries we know and their
    # output piles at the latest industry snapshot = what the station can load (freight never waits at a station in TF3).
    # Warehouses (mod rev 29+) are exported in the industries section (is_warehouse = 1), their storage piles count as
    # "out"; an entry carries kind industry / warehouse (no kind = an older mod, which only listed industries).
    # Stock lists we do not know are kept with their id only.
    piles: dict = {}
    wh_col = "i.is_warehouse" if _not_wh("i") else "NULL"
    by_sl = {r["stock_list"]: r for r in rows(f"SELECT i.industry_id, i.stock_list, i.name, {wh_col} AS is_warehouse FROM industry i WHERE i.game_id=? AND i.stock_list IS NOT NULL", (gid,))}
    sid = one("SELECT MAX(x.snapshot_id) sid FROM industry_cargo x JOIN snapshot sx ON sx.snapshot_id=x.snapshot_id WHERE sx.game_id=?", (gid,))
    if sid and sid["sid"]:
        for r in rows("""SELECT ic.industry_id, ic.cargo_id, ic.stock, ic.capacity FROM industry_cargo ic
                         WHERE ic.snapshot_id=? AND ic.direction='out' AND ic.capacity IS NOT NULL ORDER BY ic.cargo_id""", (sid["sid"],)):
            piles.setdefault(r["industry_id"], []).append({"cargo": r["cargo_id"], "amount": r["stock"] or 0, "capacity": r["capacity"]})
    for s in st:
        # what waits, per cargo: [{cargo_type, cargo, total, bad}] (mod rev 15+); None when the mod does not say
        try:
            s["waiting"] = json.loads(s["waiting"]) if s.get("waiting") else None
        except (TypeError, ValueError):
            s["waiting"] = None
        try:
            catch = json.loads(s["catch"]) if s.get("catch") else None
        except (TypeError, ValueError):
            catch = None
        if catch is None:
            s["catch"] = None
            continue
        out = []
        for c in catch:
            ind = by_sl.get(c.get("stock_list"))
            kind = "warehouse" if c.get("kind") == "warehouse" or (ind and ind["is_warehouse"]) else "industry"
            out.append({"stock_list": c.get("stock_list"), "industry_id": ind["industry_id"] if ind else None, "kind": kind,
                        "name": ind["name"] if ind else None, "stock": piles.get(ind["industry_id"], []) if ind else []})
        s["catch"] = out
    cargo_types = rows("SELECT cargo_id, name, key FROM cargo_type WHERE game_id=? ORDER BY cargo_id", (gid,))
    return {"stations": st, "cargo_types": cargo_types}


def api_station_history(q: dict) -> dict:
    """Waiting items, overflow and capacity of one station over the range, plus the lines calling there."""
    sid = int(q["id"][0])
    gid = _gid()
    hist = rows("""SELECT s.real_time, s.game_time_ms, s.year, s.month, s.day, ss.used, ss.overflow, ss.pool_capacity, ss.terminal_capacity, ss.lines
                   FROM station_state ss JOIN snapshot s USING(snapshot_id)
                   WHERE s.game_id=? AND s.real_time >= ? AND ss.station_id=? ORDER BY s.snapshot_id DESC LIMIT ?""", (gid, _since_iso(q), sid, _limit(q, 300)))
    hist.reverse()
    _stamp(hist)
    # lines calling at this station: a line stop references the station *group* (line_stop.station is not
    # resolved by the mod, it is 0), so match on the group the station belongs to
    lines = rows("""SELECT DISTINCT l.line_id, l.name, l.color_r, l.color_g, l.color_b, l.transport_modes
                    FROM station st JOIN line_stop ls ON ls.game_id=st.game_id AND ls.station_group=st.station_group
                    JOIN line l ON l.game_id=ls.game_id AND l.line_id=ls.line_id AND l.gone IS NULL
                    WHERE st.game_id=? AND st.station_id=? ORDER BY l.name""", (gid, sid))
    return {"history": hist, "lines": lines}


def api_depots(q: dict) -> dict:
    gid = _gid()
    d = rows(f"""SELECT d.depot_id, d.name, d.carrier, ds.* FROM depot d JOIN depot_state ds ON ds.depot_id=d.depot_id
                WHERE d.game_id=?{_alive("depot", "d")} AND ds.snapshot_id=(SELECT MAX(snapshot_id) FROM depot_state x WHERE x.depot_id=d.depot_id)""", (gid,))
    return {"depots": d}


def api_map(q: dict) -> dict:
    gid = _gid()
    sid = one("SELECT MAX(x.snapshot_id) sid FROM vehicle_state x JOIN snapshot sx ON sx.snapshot_id=x.snapshot_id WHERE sx.game_id=?", (gid,))
    sid = sid["sid"] if sid else None
    veh = rows("""SELECT v.vehicle_id, v.name, v.carrier, v.icon_type, v.model_key, vs.x, vs.y, vs.speed_ms, vs.state, vs.line_id, vs.stop_index, vs.load, v.capacity, vs.cargo,
                  l.color_r, l.color_g, l.color_b, l.name AS line_name
                  FROM vehicle_state vs JOIN vehicle v ON v.vehicle_id=vs.vehicle_id AND v.game_id=?
                  LEFT JOIN line l ON l.game_id=? AND l.line_id=vs.line_id
                  WHERE vs.snapshot_id=? AND vs.x IS NOT NULL""", (gid, gid, sid)) if sid else []
    # what is on board, by cargo key: {"grain": 205, "fertilizer": 11}
    ckeys = {str(r["cargo_id"]): r["key"] for r in rows("SELECT cargo_id, key FROM cargo_type WHERE game_id=?", (gid,))}
    for v in veh:
        try:
            raw = json.loads(v.pop("cargo") or "{}")
        except (TypeError, ValueError):
            raw = {}
        v["cargo"] = {ckeys.get(k, k): n for k, n in raw.items() if n}
    towns = rows("""SELECT t.town_id, t.name, t.x, t.y, ts.cap_res+ts.cap_com+ts.cap_ind AS size FROM town t
                    LEFT JOIN town_state ts ON ts.town_id=t.town_id AND ts.snapshot_id=(SELECT MAX(snapshot_id) FROM town_state x WHERE x.town_id=t.town_id)
                    WHERE t.game_id=? AND t.x IS NOT NULL""", (gid,))
    # stations, industries and depots that left the game (bulldozed, closed and removed) keep their row for the
    # history; the collector stamps them `gone`, the map only draws the living ones
    st = rows(f"SELECT station_id, name, x, y, is_cargo, is_pax FROM station s WHERE game_id=?{_alive('station', 's')} AND x IS NOT NULL", (gid,))
    # industries: also only those of the latest state, for a database filled before `gone` existed (every entity ever
    # seen under this game key, closed or from earlier saves, would litter the map with ghosts)
    ind = rows(f"""SELECT i.industry_id, i.name, i.x, i.y FROM industry i
                  WHERE i.game_id=?{_alive("industry", "i")}{_not_wh("i")} AND i.x IS NOT NULL AND (NOT EXISTS (SELECT 1 FROM industry_state) OR i.industry_id IN
                        (SELECT industry_id FROM industry_state WHERE snapshot_id=(SELECT MAX(x.snapshot_id) FROM industry_state x JOIN snapshot sx ON sx.snapshot_id=x.snapshot_id WHERE sx.game_id={int(gid)})))""", (gid,))
    dep = rows(f"""SELECT d.depot_id, d.name, d.carrier, d.x, d.y, ds.vehicles, ds.incoming FROM depot d
                  LEFT JOIN depot_state ds ON ds.depot_id=d.depot_id AND ds.snapshot_id=(SELECT MAX(snapshot_id) FROM depot_state x WHERE x.depot_id=d.depot_id)
                  WHERE d.game_id=?{_alive("depot", "d")} AND d.x IS NOT NULL""", (gid,))
    hq = one("""SELECT c.hq_id AS id, c.hq_x AS x, c.hq_y AS y FROM company c JOIN snapshot s USING(snapshot_id)
                WHERE s.game_id=? AND c.hq_x IS NOT NULL ORDER BY s.snapshot_id DESC LIMIT 1""", (gid,))
    # alerts with position
    al = rows(f"SELECT kind, entity_id, x, y FROM alert WHERE snapshot_id=(SELECT MAX(snapshot_id) FROM snapshot WHERE game_id={int(gid)}) AND x IS NOT NULL")
    # line paths: stops -> station group -> station position (first station of the group with coordinates).
    # Stops at an industry (fishing zone, oil platform, mine, sawmill...) have no station row: the game's industry
    # stations are not player stations and the mod does not export them; the stop carries the industry's name, so
    # the industry's position stands in (ships, trucks and buses serving an industry would otherwise have no route).
    paths = rows("""SELECT ls.line_id, ls.stop_index, l.name, l.color_r, l.color_g, l.color_b,
                           COALESCE(s1.x, s2.x, i.x) AS x, COALESCE(s1.y, s2.y, i.y) AS y
                    FROM line_stop ls
                    JOIN line l ON l.game_id=ls.game_id AND l.line_id=ls.line_id AND l.gone IS NULL
                    LEFT JOIN station s1 ON s1.game_id=ls.game_id AND s1.station_id=ls.station_group
                    LEFT JOIN station s2 ON s2.game_id=ls.game_id AND s2.station_group=ls.station_group
                        AND s2.station_id=(SELECT MIN(station_id) FROM station x WHERE x.game_id=ls.game_id AND x.station_group=ls.station_group AND x.x IS NOT NULL)
                    LEFT JOIN industry i ON i.game_id=ls.game_id AND i.x IS NOT NULL AND s1.x IS NULL AND s2.x IS NULL
                        AND i.industry_id=(SELECT MIN(industry_id) FROM industry y WHERE y.game_id=ls.game_id AND y.name=ls.name AND y.x IS NOT NULL)
                    WHERE ls.game_id=? ORDER BY ls.line_id, ls.stop_index""", (gid,))
    lines: dict[int, dict] = {}
    for p in paths:
        d = lines.setdefault(p["line_id"], {"line_id": p["line_id"], "name": p["name"], "color_r": p["color_r"], "color_g": p["color_g"], "color_b": p["color_b"], "points": []})
        if p["x"] is not None:
            d["points"].append([p["x"], p["y"]])
    # the sample's clocks: the dashboard moves the vehicles between two samples by game time elapsed per real
    # second (0 while paused, 1, 2, 4 at the game's speeds), so it needs both stamps of the snapshot it draws
    snap = one("SELECT game_time_ms, speed, real_time, received_at FROM snapshot WHERE snapshot_id=?", (sid,)) if sid else None
    return {"vehicles": veh, "towns": towns, "stations": st, "industries": ind, "depots": dep, "headquarters": hq, "alerts": al, "lines": list(lines.values()), "snap": snap}


def api_map_cargo(q: dict) -> dict:
    """Cargo layers of the map, per owner (town or industry), from the latest slow snapshot:
      out   : what the owner produces     [{cargo, key, rate}]            rate = produced / max production per year
      in    : what the owner needs        [{cargo, key, rate}]            rate = delivered (or supplied) / need per year
      stock : what is lying there now     [{cargo, key, amount, capacity}] towns and industry piles
    One query per table, ~200 rows, a few ms."""
    gid = _gid()
    keys = {r["cargo_id"]: r["key"] for r in rows("SELECT cargo_id, key FROM cargo_type WHERE game_id=?", (gid,))}
    out: dict = {"towns": {}, "industries": {}}
    def owner(kind, oid):
        return out[kind].setdefault(str(oid), {"out": [], "in": [], "stock": []})
    sid = one("SELECT MAX(x.snapshot_id) sid FROM industry_cargo x JOIN snapshot sx ON sx.snapshot_id=x.snapshot_id WHERE sx.game_id=?", (gid,))
    if sid and sid["sid"]:
        for r in rows(f"""SELECT ic.industry_id, ic.cargo_id, ic.direction, ic.produced_year, ic.max_prod_year, ic.consumed_year, ic.max_cons_year, ic.delivered_year, ic.stock, ic.capacity
                         FROM industry_cargo ic JOIN industry i ON i.game_id=? AND i.industry_id=ic.industry_id AND i.x IS NOT NULL{_not_wh("i")}
                         WHERE ic.snapshot_id=?""", (gid, sid["sid"])):
            o = owner("industries", r["industry_id"])
            has_rule = any(r[k] is not None for k in ("produced_year", "max_prod_year", "consumed_year", "max_cons_year", "delivered_year"))
            if r["direction"] == "out":
                mx = r["max_prod_year"] or 0
                if has_rule:
                    o["out"].append({"cargo": r["cargo_id"], "key": keys.get(r["cargo_id"]), "rate": (r["produced_year"] or 0) / mx if mx else None})
            else:
                mx = r["max_cons_year"] or 0
                if has_rule:
                    o["in"].append({"cargo": r["cargo_id"], "key": keys.get(r["cargo_id"]), "rate": (r["delivered_year"] or 0) / mx if mx else None})
            if r["capacity"] is not None:  # the pile; output piles first so what is for sale reads first
                item = {"cargo": r["cargo_id"], "key": keys.get(r["cargo_id"]), "amount": r["stock"] or 0, "capacity": r["capacity"], "direction": r["direction"]}
                (o["stock"].insert(0, item) if r["direction"] == "out" else o["stock"].append(item))
    sid = one("SELECT MAX(x.snapshot_id) sid FROM town_supply x JOIN snapshot sx ON sx.snapshot_id=x.snapshot_id WHERE sx.game_id=?", (gid,))
    if sid and sid["sid"]:
        for r in rows("""SELECT ts.town_id, ts.cargo_id, SUM(ts.v1) AS supplied, SUM(ts.v2) AS needed FROM town_supply ts
                         JOIN town t ON t.game_id=? AND t.town_id=ts.town_id AND t.x IS NOT NULL
                         WHERE ts.snapshot_id=? GROUP BY ts.town_id, ts.cargo_id""", (gid, sid["sid"])):
            need = r["needed"] or 0
            owner("towns", r["town_id"])["in"].append({"cargo": r["cargo_id"], "key": keys.get(r["cargo_id"]), "rate": (r["supplied"] or 0) / need if need else None})
    sid = one("SELECT MAX(x.snapshot_id) sid FROM town_cargo x JOIN snapshot sx ON sx.snapshot_id=x.snapshot_id WHERE sx.game_id=?", (gid,))
    if sid and sid["sid"]:
        for r in rows("""SELECT tc.town_id, tc.cargo_id, tc.stock, tc.capacity FROM town_cargo tc
                         JOIN town t ON t.game_id=? AND t.town_id=tc.town_id AND t.x IS NOT NULL WHERE tc.snapshot_id=?""", (gid, sid["sid"])):
            owner("towns", r["town_id"])["stock"].append({"cargo": r["cargo_id"], "key": keys.get(r["cargo_id"]), "amount": r["stock"] or 0, "capacity": r["capacity"]})
    return out


def api_heightmap(q: dict) -> dict:
    """Full-resolution terrain: the sidecar of db/height_<game>.png written by the collector, plus the
    URL of the picture. `available: false` until the mod has exported the map once."""
    gid = _gid()
    side = DB_PATH.parent / f"height_{gid}.json"
    if not side.is_file():
        return {"available": False}
    meta = json.loads(side.read_text(encoding="utf-8"))
    # cache key = the picture file itself (mtime + size), so a regenerated PNG is fetched even when the terrain
    # revision signature did not change
    try:
        st = (DB_PATH.parent / f"height_{gid}.png").stat()
        v = f"{int(st.st_mtime)}-{st.st_size}"
    except OSError:
        return {"available": False}
    # the sidecar describes which rows of the picture are real: when the two files disagree (a partial being
    # replaced right now - the collector writes the PNG first, then the JSON), the picture's byte size tells
    if meta.get("bytes") not in (None, st.st_size):
        return {"available": False}
    meta.update({"available": True, "game_id": gid, "url": f"/height/{gid}.png?v={v}-{meta.get('bands_done', 'x')}"})
    return meta


def api_geo(q: dict) -> dict:
    """Map geography: bounds, water contours, street/track network for the current game. The browser
    passes the geo_seq it already has; when nothing changed only {geo_seq} comes back (the full payload is a few
    hundred KB, the map tab asks on every refresh)."""
    gid = _gid()
    try:
        row = one("SELECT geo_seq, received_at, data FROM geo WHERE game_id=?", (gid,))
    except sqlite3.OperationalError:  # collector older than 0.5.0 never created the table
        row = None
    if not row:
        return {"geo_seq": None, "available": False}
    have, game = q.get("have", [None])[0], q.get("game", [None])[0]
    if have is not None and str(row["geo_seq"]) == str(have) and str(gid) == str(game):
        return {"geo_seq": row["geo_seq"], "game_id": gid, "available": True, "unchanged": True}
    data = json.loads(row["data"])
    data.update({"available": True, "game_id": gid, "received_at": row["received_at"]})
    return data


# ---------------------------------------------------------------- predicted line routes
# Until a vehicle has driven a leg (mod rev 11 reports the real MOVE_PATH edges), the route of a line is predicted on
# the exported geography: shortest path over the street edges for buses / trucks / trams, over the track edges for
# trains, over the water cells of the land/water grid for ships (so they hug the coast instead of crossing land),
# straight for aircraft. Pure Python, cached per (game, geo_seq, line stops); a 5 000-edge network takes ~50 ms per leg.
import heapq

_route_cache: dict = {"key": None, "graphs": {}, "lines": {}}


def _geo_graph(edges: list, kind_test) -> dict:
    """Undirected graph over the geo edges whose kind passes kind_test: nodes = rounded endpoints (5 m snap)."""
    def key(x, y):
        return (int(round(x / 5.0)), int(round(y / 5.0)))
    adj: dict = {}
    pos: dict = {}
    for e in edges:
        if len(e) < 5 or not kind_test(e[4]):
            continue
        a, b = key(e[0], e[1]), key(e[2], e[3])
        if a == b:
            continue
        pos.setdefault(a, (e[0], e[1])); pos.setdefault(b, (e[2], e[3]))
        d = math.hypot(e[2] - e[0], e[3] - e[1])
        adj.setdefault(a, []).append((b, d, e)); adj.setdefault(b, []).append((a, d, e))
    kept = [e for e in edges if len(e) >= 5 and kind_test(e[4])]
    # connected components, once per geography: the ruler projects both ends on the SAME component. A real network
    # has many islands (an industry's access road of 4 nodes, a depot siding, a town the player only reached by
    # rail); projecting each end on whatever segment is nearest often lands on an island and says "not connected"
    # while the main network runs 50 m further.
    comp: dict = {}
    cid = 0
    for n in adj:
        if n in comp:
            continue
        cid += 1
        stack = [n]; comp[n] = cid
        while stack:
            u = stack.pop()
            for v, _, _ in adj[u]:
                if v not in comp:
                    comp[v] = cid; stack.append(v)
    by_comp: dict = {}
    for e in kept:
        c = comp.get(key(e[0], e[1]))
        if c is not None:
            by_comp.setdefault(c, []).append(e)
    return {"adj": adj, "pos": pos, "nodes": list(pos.keys()), "edges": kept, "comp": comp, "by_comp": by_comp}


def _nearest_node(gr: dict, x: float, y: float, limit: float = 400.0):
    best, bd = None, limit * limit
    for n, (px, py) in gr["pos"].items():
        d = (px - x) ** 2 + (py - y) ** 2
        if d < bd:
            best, bd = n, d
    return best


def _dijkstra(gr: dict, a, b) -> list | None:
    """Returns the list of edge records from a to b, or None."""
    if a is None or b is None or a == b:
        return None
    dist = {a: 0.0}; prev = {}; pq = [(0.0, a)]
    pos = gr["pos"]; bx, by = pos[b]
    while pq:
        d, n = heapq.heappop(pq)
        if n == b:
            break
        if d > dist.get(n, 1e18):
            continue
        for m, w, e in gr["adj"].get(n, ()):
            nd = d + w
            if nd < dist.get(m, 1e18):
                dist[m] = nd; prev[m] = (n, e); heapq.heappush(pq, (nd, m))
    if b not in prev:
        return None
    out = []; n = b
    while n != a:
        p, e = prev[n]; out.append(e); n = p
    out.reverse()
    return out


def _geo_graphs(gid: int, geo_seq, geo: dict) -> dict:
    """The road and rail graphs of the current geography, built once per (game, geo_seq) and shared by the predicted
    routes and the ruler (building both takes ~30 ms on 5 000 edges)."""
    key = (gid, geo_seq)
    if _route_cache.get("graph_key") != key:
        edges = geo.get("edges") or []
        # kind bit 8 (mod rev 21+): scenery track inside an industry, no train runs there - not part of the rail graph
        _route_cache["graphs"] = {"road": _geo_graph(edges, lambda k: (k & 1) == 0), "rail": _geo_graph(edges, lambda k: (k & 9) == 1)}
        _route_cache["graph_key"] = key
    return _route_cache["graphs"]


def api_distance(q: dict) -> dict:
    """Ruler helper: shortest distance over the existing network between two map points, by road and by rail.
    ?ax=&ay=&bx=&by= (world metres). Each end is projected on the nearest segment of that network, whatever the
    distance; the answer gives the two approach walks and the network length ({mode}_parts) and the polyline. A mode
    is never null once the network has a segment: when the two ends are not connected by it the proposal is to build
    straight from A to B ({mode}_gap true, one dashed leg, no network part). Lengths are sums of
    straight segments (curves are slightly under-measured). Read only, nothing is sent to the game."""
    gid = _gid()
    try:
        pt = [float(q.get(k, ["nan"])[0]) for k in ("ax", "ay", "bx", "by")]
    except ValueError:
        return {"error": "ax, ay, bx, by required"}
    if any(math.isnan(v) for v in pt):
        return {"error": "ax, ay, bx, by required"}
    grow = one("SELECT geo_seq, data FROM geo WHERE game_id=?", (gid,))
    if not grow:
        return {"available": False}
    graphs = _geo_graphs(gid, grow["geo_seq"], json.loads(grow["data"]))
    out: dict = {"available": True, "air": math.hypot(pt[2] - pt[0], pt[3] - pt[1])}
    t0 = time.time()
    for mode in ("road", "rail"):
        r = _network_distance(graphs[mode], pt[0], pt[1], pt[2], pt[3])
        out[mode] = r["total"] if r else None
        if r:
            out[mode + "_parts"] = [r["approach_a"], r["network"], r["approach_b"]]
            out[mode + "_points"] = r["points"]  # the way over the existing network
            out[mode + "_legs"] = r["legs"]      # the two straight legs to build, A -> network and network -> B
            out[mode + "_gap"] = r["gap"]        # True when A and B are on separate networks: the second leg bridges them
    # fastest vehicle the player owns per carrier (km/h): the speed the ruler times the trip with. TRAM counts as road.
    for row in rows("""SELECT CASE WHEN carrier='TRAM' THEN 'ROAD' ELSE carrier END AS c, MAX(top_speed) AS v FROM vehicle
                       WHERE game_id=? AND top_speed IS NOT NULL AND carrier IN ('ROAD','TRAM','RAIL') GROUP BY c""", (gid,)):
        out[row["c"].lower() + "_kmh"] = row["v"]
    out["ms"] = int((time.time() - t0) * 1000)
    return out


def _project(edges: list, x: float, y: float):
    """Nearest point of these segments to (x, y): (edge, t in [0, 1], px, py, distance). Scans every segment (a few ms)."""
    best = None
    for e in edges:
        dx, dy = e[2] - e[0], e[3] - e[1]
        l2 = dx * dx + dy * dy
        tt = 0.0 if l2 == 0 else max(0.0, min(1.0, ((x - e[0]) * dx + (y - e[1]) * dy) / l2))
        px, py = e[0] + tt * dx, e[1] + tt * dy
        d = math.hypot(px - x, py - y)
        if best is None or d < best[4]:
            best = (e, tt, px, py, d)
    return best


def _network_distance(gr: dict, ax: float, ay: float, bx: float, by: float) -> dict | None:
    """Shortest way over one network between two arbitrary map points. Both ends are projected on the SAME connected
    component, chosen by the approach walks: the component that A and B reach with the least building (approach A +
    approach B) is the one the ruler routes over. Not the cheapest total: with that, a 4-node access road near the
    middle "wins" against the real network because two straight walks are shorter than the roads. Candidates within
    1.5x the best approach sum are also routed and the shortest total among them is kept (a slightly farther
    network with a direct way beats a nearer one that goes round). The answer is always a real way over some
    component, its approach walks drawn dashed by the dashboard (= to build); the "gap" answer (build straight from
    A to B) is kept only for the degenerate case where no component yields a route."""
    if not gr["edges"]:
        return None
    best_r = None
    cands = []
    for _, edges in gr["by_comp"].items():
        pa, pb = _project(edges, ax, ay), _project(edges, bx, by)
        if pa and pb:
            cands.append((pa[4] + pb[4], edges, pa, pb))
    cands.sort(key=lambda c: c[0])
    air = math.hypot(bx - ax, by - ay)
    for s, edges, pa, pb in cands:
        if best_r is not None and s > cands[0][0] * 1.5:
            break
        r = _component_distance(gr, edges, pa, pb, ax, ay, bx, by)
        if r and (best_r is None or r["total"] < best_r["total"]):
            best_r = r
    if best_r is None:
        # no component holds both ends: the proposal is to build straight from A to B. Flagged "gap" so the
        # dashboard shows the whole thing dashed.
        return {"approach_a": 0.0, "network": 0.0, "approach_b": air, "total": air, "gap": True,
                "points": [], "legs": [[[ax, ay], [bx, by]]]}
    return best_r


def _component_distance(gr: dict, edges: list, pa, pb, ax: float, ay: float, bx: float, by: float) -> dict | None:
    """Shortest way within one connected component, given the two projections (see _project); the search starts
    from both ends of the first segment and may finish at either end of the target segment. None when the search
    fails (should not happen inside one component)."""
    def key(x, y):
        return (int(round(x / 5.0)), int(round(y / 5.0)))
    ea, ta, pax, pay, da = pa
    eb, tb, pbx, pby, db = pb
    la, lb = math.hypot(ea[2] - ea[0], ea[3] - ea[1]), math.hypot(eb[2] - eb[0], eb[3] - eb[1])
    if ea is eb:  # both on the same segment
        net = abs(ta - tb) * la
        return {"approach_a": da, "network": net, "approach_b": db, "total": da + net + db, "gap": False,
                "points": [[pax, pay], [pbx, pby]], "legs": [[[ax, ay], [pax, pay]], [[pbx, pby], [bx, by]]]}
    srcs = {key(ea[0], ea[1]): ta * la, key(ea[2], ea[3]): (1 - ta) * la}
    dsts = {key(eb[0], eb[1]): tb * lb, key(eb[2], eb[3]): (1 - tb) * lb}
    dist = dict(srcs); prev = {}; pq = [(d, n) for n, d in srcs.items()]; heapq.heapify(pq)
    best, best_n = None, None
    while pq:
        d, n = heapq.heappop(pq)
        if d > dist.get(n, 1e18):
            continue
        if n in dsts and (best is None or d + dsts[n] < best):
            best, best_n = d + dsts[n], n
        if best is not None and d >= best:
            break
        for m, w, e in gr["adj"].get(n, ()):
            nd = d + w
            if nd < dist.get(m, 1e18):
                dist[m] = nd; prev[m] = (n, e); heapq.heappush(pq, (nd, m))
    pos = gr["pos"]
    if best is None:
        return None
    nodes = [best_n]; n = best_n
    while n in prev:
        n = prev[n][0]; nodes.append(n)
    nodes.reverse()
    pts = [[pax, pay]] + [[pos[n][0], pos[n][1]] for n in nodes] + [[pbx, pby]]
    return {"approach_a": da, "network": best, "approach_b": db, "total": da + best + db, "gap": False,
            "points": pts, "legs": [[[ax, ay], [pax, pay]], [[pbx, pby], [bx, by]]]}


def _water_route(geo: dict, ax: float, ay: float, bx: float, by: float) -> list | None:
    """A* over the water cells of the land/water grid (8-neighbour); returns a polyline [[x, y], ...] or None."""
    grid, rowsrl, bounds = geo.get("grid"), geo.get("water_rows"), geo.get("bounds")
    if not grid or not rowsrl or not bounds:
        return None
    nx, ny = grid
    cw, ch = (bounds[2] - bounds[0]) / nx, (bounds[3] - bounds[1]) / ny
    water = [bytearray(nx) for _ in range(ny)]
    for r, line in enumerate(rowsrl[:ny]):
        col, on = 0, False
        for n in str(line).split(","):
            n = int(n or 0)
            if on:
                for k in range(col, min(nx, col + n)):
                    water[r][k] = 1
            col += n; on = not on
    def cell(x, y):
        c = min(nx - 1, max(0, int((x - bounds[0]) / cw))); r = min(ny - 1, max(0, int((bounds[3] - y) / ch)))
        return (c, r)
    def centre(c):
        return [bounds[0] + (c[0] + 0.5) * cw, bounds[3] - (c[1] + 0.5) * ch]
    def nearest_water(c, rad=6):
        if water[c[1]][c[0]]:
            return c
        best, bd = None, 1e9
        for dr in range(-rad, rad + 1):
            for dc in range(-rad, rad + 1):
                cc, rr = c[0] + dc, c[1] + dr
                if 0 <= cc < nx and 0 <= rr < ny and water[rr][cc] and dc * dc + dr * dr < bd:
                    best, bd = (cc, rr), dc * dc + dr * dr
        return best
    s, t = nearest_water(cell(ax, ay)), nearest_water(cell(bx, by))
    if s is None or t is None:
        return None
    # cost: 1 per step (1.414 diagonal) + a small penalty next to land so the route keeps a little off the shore
    def shore(c):
        for dc, dr in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            cc, rr = c[0] + dc, c[1] + dr
            if not (0 <= cc < nx and 0 <= rr < ny) or not water[rr][cc]:
                return 0.6
        return 0.0
    h = lambda c: math.hypot(c[0] - t[0], c[1] - t[1])
    g = {s: 0.0}; prev = {}; pq = [(h(s), s)]; seen = set()
    while pq:
        _, c = heapq.heappop(pq)
        if c == t:
            break
        if c in seen:
            continue
        seen.add(c)
        for dc in (-1, 0, 1):
            for dr in (-1, 0, 1):
                if not dc and not dr:
                    continue
                m = (c[0] + dc, c[1] + dr)
                if not (0 <= m[0] < nx and 0 <= m[1] < ny) or not water[m[1]][m[0]]:
                    continue
                if dc and dr and not (water[c[1]][m[0]] and water[m[1]][c[0]]):
                    continue  # no corner cutting through land
                ng = g[c] + (1.4142 if dc and dr else 1.0) + shore(m)
                if ng < g.get(m, 1e18):
                    g[m] = ng; prev[m] = c; heapq.heappush(pq, (ng + h(m), m))
    if t not in prev and t != s:
        return None
    path = [t]; c = t
    while c != s:
        c = prev[c]; path.append(c)
    path.reverse()
    pts = [[ax, ay]] + [centre(c) for c in path[1:-1]] + [[bx, by]]
    # thin collinear-ish points (keep every change of direction)
    out = [pts[0]]
    for i in range(1, len(pts) - 1):
        a, b, c = out[-1], pts[i], pts[i + 1]
        if abs((b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0])) > 1.0:
            out.append(b)
    out.append(pts[-1])
    return out


def _line_mode(transport_modes) -> str:
    try:
        tm = set(json.loads(transport_modes) if isinstance(transport_modes, str) else (transport_modes or []))
    except (TypeError, ValueError):
        tm = set()
    if tm & {7, 8}:
        return "rail"
    if tm & {10, 12}:
        return "water"
    if tm & {9, 11, 13}:
        return "air"
    return "road"  # bus, truck, tram (trams run on street edges)


def predicted_routes(gid: int) -> dict:
    """{line_id: {"mode", "legs": [{"stop": i, "edges": [ids]} | {"stop": i, "points": [[x, y], ...]}]}} for every line
    with 2+ located stops. Cached until the geography or the set of stops changes."""
    grow = one("SELECT geo_seq, data FROM geo WHERE game_id=?", (gid,))
    if not grow:
        return {}
    stops = rows("""SELECT ls.line_id, ls.stop_index, l.transport_modes, COALESCE(s1.x, s2.x, i.x) AS x, COALESCE(s1.y, s2.y, i.y) AS y
                    FROM line_stop ls JOIN line l ON l.game_id=ls.game_id AND l.line_id=ls.line_id AND l.gone IS NULL
                    LEFT JOIN station s1 ON s1.game_id=ls.game_id AND s1.station_id=ls.station_group
                    LEFT JOIN station s2 ON s2.game_id=ls.game_id AND s2.station_group=ls.station_group
                        AND s2.station_id=(SELECT MIN(station_id) FROM station x WHERE x.game_id=ls.game_id AND x.station_group=ls.station_group AND x.x IS NOT NULL)
                    LEFT JOIN industry i ON i.game_id=ls.game_id AND i.x IS NOT NULL AND s1.x IS NULL AND s2.x IS NULL
                        AND i.industry_id=(SELECT MIN(industry_id) FROM industry y WHERE y.game_id=ls.game_id AND y.name=ls.name AND y.x IS NOT NULL)
                    WHERE ls.game_id=? ORDER BY ls.line_id, ls.stop_index""", (gid,))
    key = (gid, grow["geo_seq"], tuple((s["line_id"], s["stop_index"], s["x"], s["y"]) for s in stops))
    if _route_cache["key"] == key:
        return _route_cache["lines"]
    geo = json.loads(grow["data"])
    graphs = _geo_graphs(gid, grow["geo_seq"], geo)
    by_line: dict = {}
    for s in stops:
        by_line.setdefault(s["line_id"], {"modes": s["transport_modes"], "stops": []})
        if s["x"] is not None:
            by_line[s["line_id"]]["stops"].append((s["stop_index"], s["x"], s["y"]))
    out: dict = {}
    t0 = time.time()
    for lid, d in by_line.items():
        st = d["stops"]
        if len(st) < 2:
            continue
        mode = _line_mode(d["modes"])
        legs = []
        n = len(st)
        for i in range(n):
            a, b = st[i], st[(i + 1) % n]
            if n == 2 and i == 1:
                break  # a shuttle: one leg, the way back is the same
            if mode in ("road", "rail"):
                gr = graphs[mode]
                p = _dijkstra(gr, _nearest_node(gr, a[1], a[2]), _nearest_node(gr, b[1], b[2]))
                if p:
                    legs.append({"stop": b[0], "edges": [e[5] for e in p if len(e) > 5]})
                    continue
            elif mode == "water":
                p = _water_route(geo, a[1], a[2], b[1], b[2])
                if p:
                    legs.append({"stop": b[0], "points": p}); continue
            legs.append({"stop": b[0], "points": [[a[1], a[2]], [b[1], b[2]]]})
        out[lid] = {"mode": mode, "legs": legs}
    console.say(f"line routes predicted for {len(out)} lines in {int((time.time() - t0) * 1000)} ms", "info")
    _route_cache.update({"key": key, "lines": out})
    return out


def api_line_paths(q: dict) -> dict:
    """Where each line runs: {line_id: {"mode", "legs": [{stop, edges: [edge entity ids]} | {stop, points}]}}.
    Legs driven by a vehicle (MOVE_PATH) are real; the others are predicted on the geography
    (see predicted_routes) and flagged "predicted". `stamp` lets the browser skip an unchanged answer."""
    gid = _gid()
    try:
        rs = rows("SELECT line_id, stop_index, edges, received_at FROM line_path WHERE game_id=? ORDER BY line_id, stop_index", (gid,))
    except sqlite3.OperationalError:
        rs = []
    real: dict = {}
    for r in rs:
        real.setdefault(r["line_id"], {})[r["stop_index"]] = json.loads(r["edges"])
    pred = predicted_routes(gid)
    stamp = f"{max((r['received_at'] for r in rs), default='')}|{_route_cache['key'] and hash(_route_cache['key'])}"
    if q.get("have", [None])[0] == stamp:
        return {"stamp": stamp, "unchanged": True}
    out: dict = {}
    for lid in set(real) | set(pred):
        legs = []
        pl = pred.get(lid, {}).get("legs", [])
        seen = set()
        for leg in pl:
            s = leg["stop"]; seen.add(s)
            if lid in real and s in real[lid]:
                legs.append({"stop": s, "edges": real[lid][s]})
            else:
                legs.append(dict(leg, predicted=True))
        for s, e in sorted((real.get(lid) or {}).items()):
            if s not in seen:
                legs.append({"stop": s, "edges": e})
        out[lid] = {"mode": pred.get(lid, {}).get("mode"), "legs": legs}
    return {"stamp": stamp, "lines": out}


DETAIL_FETCH_CAP = 20000  # 2 h at 2 s = 3600 rows per series; generous bound for the SQL
# Ranges follow the SIMULATION clock. The game has two clocks: the simulation (game_time_ms, which drives vehicles,
# running costs and the finance report: one financial year = 365 days x 4 s = 1460 s of simulation,
# base/model_metadata_util.lua) and the calendar (the date shown, for vehicle availability), which the player can slow
# down or pause while money keeps flowing. "1 year" is therefore a finance-report year whatever the calendar does, and
# a paused game adds nothing to any range. One range per question the player asks:
#   run  - "did my last change pay?"  since the game was last set running (speed 0 -> >0), or the last reload
#   1gm  - "right now"                 the last month played
#   1gy  - "this year"                 1460 s
#   5gy  - "the trend"                 7300 s
#   all  - everything recorded
# The collector keeps one timeline per save (a reload deletes what was recorded beyond it), so the clock is monotonic
# and a range is "snapshots whose clock is inside the window"; the first of them gives the real-time bound every
# history query filters on. Every point also carries `gt` (simulation seconds), the x axis of the charts.
GAME_RANGES = {"1gm": 1, "1gy": 12, "5gy": 60}
GAME_YEAR_MS = 365 * 4 * 1000
# earlier dashboards sent real-minute ranges and "6gm": map them so old links and saved settings keep working
RANGE_ALIASES = {"5m": "1gm", "10m": "1gm", "15m": "1gm", "20m": "1gm", "30m": "1gm", "45m": "1gm", "1h": "1gy", "6gm": "1gy"}
RANGES = {"run", "1gm", "1gy", "5gy", "all"}


def _range(q: dict) -> str:
    r = q.get("range", ["all"])[0]
    r = RANGE_ALIASES.get(r, r)
    return r if r in RANGES else "all"


def _epoch(iso_str: str) -> float:
    return datetime.datetime.fromisoformat(iso_str).timestamp()


def _run_start(gid: int) -> dict | None:
    """First snapshot of the current run: the one after the latest pause (speed 0 while the simulation did not
    advance) - or after the latest reload, whichever is later. Paused points before it are left out, so the chart
    starts where the player pressed play."""
    last = one("SELECT snapshot_id, game_time_ms FROM snapshot WHERE game_id=? AND game_time_ms IS NOT NULL ORDER BY snapshot_id DESC LIMIT 1", (gid,))
    if not last:
        return None
    # latest snapshot whose clock is strictly below the previous one: impossible on a clean timeline, so instead
    # look for the latest snapshot taken while paused and whose clock is below the current one (a pause the game
    # has moved on from)
    pause = one("""SELECT MAX(snapshot_id) AS sid FROM snapshot WHERE game_id=? AND speed=0 AND game_time_ms < ?""", (gid, last["game_time_ms"]))
    return one("SELECT MIN(real_time) AS rt FROM snapshot WHERE game_id=? AND snapshot_id > ?", (gid, (pause and pause["sid"]) or 0))


def _range_secs(rng: str) -> float:
    """Seconds of real time covered by the range (0 = everything). A game-time range is measured on the snapshots of
    the current game: the first one whose simulation clock is inside the window gives the bound."""
    if rng == "all":
        return 0
    gid = _gid()
    if rng == "run":
        first = _run_start(gid)
        return max(1.0, time.time() - _epoch(first["rt"])) if first and first["rt"] else 0
    months = GAME_RANGES.get(rng)
    if not months:
        return 0
    last = one("SELECT snapshot_id, game_time_ms FROM snapshot WHERE game_id=? AND game_time_ms IS NOT NULL ORDER BY snapshot_id DESC LIMIT 1", (gid,))
    if not last:
        return 0
    bound = last["game_time_ms"] - months * GAME_YEAR_MS // 12
    if _timeline_clean():
        first = one("SELECT MIN(real_time) AS rt FROM snapshot WHERE game_id=? AND game_time_ms >= ?", (gid, bound))
        # a paused game (or one that just reloaded) has played little since: a window measured on the clock alone
        # could hold a handful of identical points. Widen it until it holds at least 20 distinct clock values, so
        # "1 month" always means the last month played, not the last month of a stopped pendulum.
        n = one("SELECT COUNT(DISTINCT game_time_ms) AS n FROM snapshot WHERE game_id=? AND game_time_ms >= ?", (gid, bound))
        if n and n["n"] < 20:
            wider = one("""SELECT MIN(real_time) AS rt FROM (SELECT real_time FROM snapshot WHERE game_id=? AND game_time_ms IS NOT NULL
                           GROUP BY game_time_ms ORDER BY game_time_ms DESC LIMIT 20)""", (gid,))
            if wider and wider["rt"]:
                first = wider
    else:
        # database not yet cleaned by a collector of this version (reloaded branches still inside): walk the current
        # run only - the latest row whose clock is below the bound, or ahead of the last one, ends the search
        edge = one("""SELECT MAX(snapshot_id) AS sid FROM snapshot WHERE game_id=? AND snapshot_id <= ?
                      AND (game_time_ms < ? OR game_time_ms > ?)""", (gid, last["snapshot_id"], bound, last["game_time_ms"]))
        first = one("SELECT MIN(real_time) AS rt FROM snapshot WHERE game_id=? AND snapshot_id > ?", (gid, (edge and edge["sid"]) or 0))
    if not first or not first["rt"]:
        return 0
    return max(1.0, time.time() - _epoch(first["rt"]))


_timeline_state = {"v": None, "at": 0.0}


def _timeline_clean() -> bool:
    """True once the collector applied the one-timeline rule (PRAGMA user_version >= 3); checked every 30 s."""
    now = time.time()
    if now - _timeline_state["at"] > 30:
        r = one("PRAGMA user_version")
        _timeline_state["v"] = (r or {}).get("user_version", 0)
        _timeline_state["at"] = now
    return (_timeline_state["v"] or 0) >= 3


def _since_iso(q: dict) -> str:
    secs = _range_secs(_range(q))
    return datetime.datetime.fromtimestamp(time.time() - secs).isoformat(timespec="seconds") if secs else "0000"


def _gt(h: dict) -> None:
    """Simulation seconds of a row (None when the snapshot had no clock): the x axis of the charts."""
    g = h.get("game_time_ms")
    h["gt"] = g / 1000 if isinstance(g, (int, float)) else None


def _stamp(hist: list[dict]) -> None:
    for h in hist:
        h["ts"] = _epoch(h["real_time"])
        h["agg"] = 0
        _gt(h)


def _merged_series(gid: int, rng: str, limit: int, detail_sql: str, agg_sql: str, extra: tuple = (),
                   detail: list[dict] | None = None) -> list[dict]:
    """Time series = per-minute aggregates (older) + per-snapshot detail (recent), both inside the range.
    Every row gets `ts` (unix seconds) and `agg` (0 = detail, 60 = one-minute bucket).
    `limit` bounds the number of detail rows (most recent first) and, when the result is still too dense,
    the detail part is thinned to roughly `limit` points so the browser never gets more than it can draw."""
    secs = _range_secs(rng)
    since_ts = time.time() - secs if secs else 0
    since_iso = datetime.datetime.fromtimestamp(since_ts).isoformat(timespec="seconds") if secs else "0000"
    # fetch the whole detail window (bounded by the collector's retention, ~2 h) and thin afterwards,
    # so the aggregate/detail boundary never shows a hole
    if detail is None:
        detail = rows(detail_sql, (gid, since_iso) + extra + (DETAIL_FETCH_CAP,))
        detail.reverse()
    else:  # precomputed, oldest first (see _fleet_detail)
        detail = [dict(d) for d in detail if (d["real_time"] or "") >= since_iso]
    for d in detail:
        d["ts"] = _epoch(d["real_time"])
        d["agg"] = 0
        _gt(d)
    if len(detail) > limit:
        step = len(detail) / limit
        detail = [detail[int(i * step)] for i in range(limit)] + [detail[-1]]
    first_detail_ts = detail[0]["ts"] if detail else time.time()
    agg = rows(agg_sql, (gid, int(since_ts // 60) * 60 if secs else 0) + extra)
    out = []
    for a in agg:
        if a["bucket"] + 60 > first_detail_ts:  # overlap: detail wins
            continue
        a["ts"] = a["bucket"]
        a["agg"] = 60
        a["real_time"] = datetime.datetime.fromtimestamp(a["bucket"]).isoformat(timespec="seconds")
        _gt(a)
        out.append(a)
    out.extend(detail)
    return out


def _limit(q: dict, default: int, cap: int = 5000) -> int:
    try:
        return max(10, min(cap, int(q.get("limit", [default])[0])))
    except (TypeError, ValueError):
        return default


def _int_param(q: dict, name: str, default: int, lo: int, hi: int) -> int:
    try:
        return max(lo, min(hi, int(q.get(name, [default])[0])))
    except (TypeError, ValueError):
        return default


# ---------------------------------------------------------------- which game the pages show
# Normally the game of the newest snapshot. While the game is closed (no snapshot for LIVE_MAX_AGE_S) the user may
# pick another save recorded in the database to think about it offline: POST /api/select_game. The choice is held
# in memory and shared by every browser; the live game takes over again as soon as a fresh snapshot arrives.
LIVE_MAX_AGE_S = 120
_selected_game: dict = {"gid": None}
_select_lock = threading.Lock()


def _latest_snapshot() -> dict | None:
    return one("SELECT snapshot_id, game_id, real_time, received_at FROM snapshot ORDER BY snapshot_id DESC LIMIT 1")


def _live_state() -> dict:
    """{fresh, age_s, latest_gid}: fresh = the game wrote within LIVE_MAX_AGE_S (export time, not import time)."""
    s = _latest_snapshot()
    if not s:
        return {"fresh": False, "age_s": None, "latest_gid": None}
    age = time.time() - _epoch(s["real_time"] or s["received_at"])
    return {"fresh": age < LIVE_MAX_AGE_S, "age_s": age, "latest_gid": s["game_id"]}


def _gid() -> int:
    live = _live_state()
    with _select_lock:
        sel = _selected_game["gid"]
        if sel is not None and live["fresh"]:
            _selected_game["gid"] = sel = None  # the game is back: show it
    if sel is not None:
        return sel
    return live["latest_gid"] if live["latest_gid"] is not None else -1


def select_game(body: dict) -> dict:
    """POST /api/select_game {key} (or {key: null} to go back to the latest). Refused while the game is live."""
    key = body.get("key")
    with _select_lock:
        if key is None:
            _selected_game["gid"] = None
            return {"ok": True, "selected": None}
        if _live_state()["fresh"]:
            raise ValueError("the game is running: it decides which save is shown")
        r = one("SELECT game_id FROM game WHERE key=?", (str(key),))
        if not r:
            raise ValueError("unknown save")
        _selected_game["gid"] = r["game_id"]
        return {"ok": True, "selected": key}


# ---------------------------------------------------------------- camera views (saved next to the database)
# db/camera_views.json = { "<game key>": [ {id, name, x, y, dist, angle, pitch}, ... ] }. Views belong to a savegame
# (map coordinates), so they are keyed by the collector's game key ("player:<entity>"). Kept out of the database on
# purpose: the database is a rebuildable cache, the views are the player's own work.
VIEWS_MAX = 9       # Shift+1..9 on the dashboard
VIEWS_NAME_MAX = 40
_views_lock = threading.Lock()


def _views_path(name: str = "camera_views") -> Path:
    return DB_PATH.parent / f"{name}.json"


def _views_load(name: str = "camera_views") -> dict:
    p = _views_path(name)
    if not p.exists():
        return {}
    try:
        d = json.loads(p.read_text(encoding="utf-8"))
        return d if isinstance(d, dict) else {}
    except (ValueError, OSError):
        return {}


def _views_save(d: dict, name: str = "camera_views") -> None:
    p = _views_path(name)
    p.parent.mkdir(parents=True, exist_ok=True)
    tmp = p.with_suffix(".json.tmp")
    tmp.write_text(json.dumps(d, indent=1, ensure_ascii=False), encoding="utf-8")
    tmp.replace(p)


# db/travellings.json = { "<game key>": [ {id, name, kind, ...spec}, ... ] } - saved camera travellings.
# A travelling is a recipe, not a baked path: {kind: "view", view: <view id>, move, dir, amp} | {kind: "chain"} |
# {kind: "line", line: <line id>} plus the shared settings {dur, loop, music, vol, tail, alt?}; it is rebuilt from the
# current state when played (a line tour over today's vehicles, a view that follows its vehicle...).
TRAVEL_MAX = 20
TRAVEL_NUM = ("dur", "amp", "vol", "alt", "dir", "view", "line")
TRAVEL_STR = ("kind", "move", "music")
TRAVEL_BOOL = ("loop", "tail")


def _travel_clean(spec: dict) -> dict:
    out = {}
    for k in TRAVEL_NUM:
        v = spec.get(k)
        if isinstance(v, (int, float)) and not isinstance(v, bool) and math.isfinite(v):
            out[k] = v
    for k in TRAVEL_STR:
        v = spec.get(k)
        if isinstance(v, str) and len(v) <= 200:
            out[k] = v
    for k in TRAVEL_BOOL:
        if k in spec:
            out[k] = bool(spec.get(k))
    # a chain names its views in order (ids of saved camera views); without it, every view of the panel
    views = spec.get("views")
    if isinstance(views, list):
        out["views"] = [int(v) for v in views if isinstance(v, (int, float)) and not isinstance(v, bool) and math.isfinite(v)][:VIEWS_MAX]
    # a place picked by the random travelling (station, town, industry): the framing itself, not a saved view
    spot = spec.get("spot")
    if isinstance(spot, dict):
        s = {k: float(spot[k]) for k in ("x", "y", "dist", "angle", "pitch") if isinstance(spot.get(k), (int, float)) and not isinstance(spot.get(k), bool) and math.isfinite(spot[k])}
        if len(s) == 5:
            s["name"] = str(spot.get("name") or "")[:VIEWS_NAME_MAX]
            out["spot"] = s
    if out.get("kind") not in ("view", "chain", "line", "spot") or (out["kind"] == "spot" and "spot" not in out):
        raise ValueError("bad travelling kind")
    return out


# Export of a travelling for the game's own camera tool (Camera Manager, shown when the game runs in debug mode):
# <userdata>/keyframes/tf3dash_<name>.lua, next to the export folder (heightmaps). The mod cannot write there (the game
# lets mods write to three folders only), the companion can. The dashboard samples the travelling (eye position,
# heading, pitch every 0.5 s); the Lua is written here from numbers only, in the layout of the files the tool saves
# itself: function data() return { camera = { {angle, fovY, pitch, position, roll, speed, time}, ... }, ... } end.
# Only tf3dash_ files are ever written (a re-export of the same travelling replaces its own file, nothing else).
KEYFRAMES_MAX = 4000
_KF_SLUG = re.compile(r"[^A-Za-z0-9_-]+")
_KF_MUSIC = re.compile(r"[A-Za-z0-9_-]*::/[A-Za-z0-9_\-/. ']+\.ogg")


def keyframes_dir() -> Path:
    d = cmd_dir() or tf3paths.export_dir()
    if d is None:
        raise ValueError("Transport Fever 3 userdata folder not found (start the game with the mod once, or set export_dir in config.json)")
    return d.parent / "keyframes"


def write_keyframes(body: dict) -> dict:
    """POST /api/keyframes: {name, keys: [{t, x, y, z, angle, pitch, fov}], music?} -> {file, name, keys, duration}."""
    import unicodedata
    raw = unicodedata.normalize("NFKD", str(body.get("name") or "")).encode("ascii", "ignore").decode()
    slug = _KF_SLUG.sub("_", raw).strip("_")[:40] or "travelling"
    keys = body.get("keys")
    if not isinstance(keys, list) or not 2 <= len(keys) <= KEYFRAMES_MAX:
        raise ValueError(f"keys: 2..{KEYFRAMES_MAX} keyframes")

    def n(k: dict, f: str, lo: float, hi: float) -> float:
        v = k.get(f)
        if not isinstance(v, (int, float)) or isinstance(v, bool) or not math.isfinite(v) or not lo <= v <= hi:
            raise ValueError(f"keyframe {f} out of range")
        return float(v)
    out, last = [], -1.0
    for k in keys:
        if not isinstance(k, dict):
            raise ValueError("keyframe must be an object")
        t = n(k, "t", 0, 36000)
        if t < last:
            raise ValueError("keyframe times must not go back")
        last = t
        x, y, z = n(k, "x", -1e5, 1e5), n(k, "y", -1e5, 1e5), n(k, "z", -1e4, 1e5)
        a, p, fov = n(k, "angle", -1e4, 1e4), n(k, "pitch", -1.6, 1.6), n(k, "fov", 0.05, 3.0)
        out += ["\t\t\t{ ", f"\t\t\t\tangle = {a:.6f},", f"\t\t\t\tfovY = {fov:.6f},", f"\t\t\t\tpitch = {p:.6f},",
                f"\t\t\t\tposition = {{ {x:.3f}, {y:.3f}, {z:.3f}, }},", "\t\t\t\troll = 0,", "\t\t\t\tspeed = 50,",
                f"\t\t\t\ttime = {round(t, 3):g},", "\t\t\t},"]
    music = body.get("music")
    music = music if isinstance(music, str) and len(music) < 200 and _KF_MUSIC.fullmatch(music) else ""
    text = "\n".join(["function data()", "return { ", "\t\tcamera = {", *out, "\t\t},", "\t\tenvironmentParams = { },", "\t\tfades = { },",
                      "\t\tmusic = " + lua_literal(music) + ",", "\t\tportraits = { },", "\t\tsubtitles = { },", "\t\tvoiceOvers = { },",
                      "\t}", "end", ""])
    d = keyframes_dir()
    d.mkdir(parents=True, exist_ok=True)  # the folder exists once the game's camera tool saved something; created otherwise
    target = d / f"tf3dash_{slug}.lua"
    tmp = target.with_suffix(".tmp")
    tmp.write_text(text, encoding="utf-8")
    tmp.replace(target)
    console.say(f"keyframes written: {target} ({len(keys)} keys, {last:.0f} s)", "info")
    return {"file": str(target), "name": "keyframes/" + target.name, "keys": len(keys), "duration": last}


def api_travellings(q: dict) -> dict:
    key = _game_key()
    return {"game": key, "items": _views_load("travellings").get(key, []) if key else [], "max": TRAVEL_MAX}


def edit_travellings(body: dict) -> dict:
    """POST /api/travellings: {action: add|update|rename|delete|move, id?, name?, spec?, delta?}."""
    key = _game_key()
    if not key:
        raise ValueError("no game in the database yet")
    action = str(body.get("action", ""))
    with _views_lock:
        store = _views_load("travellings")
        items = [v for v in store.get(key, []) if isinstance(v, dict)]
        tid = body.get("id")
        idx = next((i for i, v in enumerate(items) if v.get("id") == tid), None)
        if action == "add":
            if len(items) >= TRAVEL_MAX:
                raise ValueError(f"at most {TRAVEL_MAX} travellings")
            name = str(body.get("name") or "").strip()[:VIEWS_NAME_MAX] or f"Travelling {len(items) + 1}"
            items.append({"id": max([v.get("id", 0) for v in items] + [0]) + 1, "name": name, **_travel_clean(body.get("spec") or {})})
        elif idx is None:
            raise ValueError("unknown travelling")
        elif action == "update":
            name = items[idx]["name"]; iid = items[idx]["id"]
            items[idx] = {"id": iid, "name": name, **_travel_clean({**items[idx], **(body.get("spec") or {})})}
        elif action == "rename":
            name = str(body.get("name") or "").strip()[:VIEWS_NAME_MAX]
            if not name:
                raise ValueError("empty name")
            items[idx]["name"] = name
        elif action == "delete":
            items.pop(idx)
        elif action == "move":
            j = idx + (1 if body.get("delta", 0) > 0 else -1)
            if 0 <= j < len(items):
                items[idx], items[j] = items[j], items[idx]
        else:
            raise ValueError(f"unknown action: {action}")
        store[key] = items
        _views_save(store, "travellings")
    return {"game": key, "items": items, "max": TRAVEL_MAX}


def _game_key() -> str | None:
    """Key of the game the pages show (see _gid)."""
    if not DB_PATH.exists():
        return None
    gid = _gid()
    r = one("SELECT key FROM game WHERE game_id=?", (gid,)) if gid >= 0 else None
    return r["key"] if r else None


def _view_num(v, name: str) -> float:
    if not isinstance(v, (int, float)) or isinstance(v, bool) or not math.isfinite(v):
        # the camera block of the latest snapshot lacks a number: mod older than rev 7, or a snapshot written while
        # the camera API was unavailable (loading screen) - say so instead of "bad dist"
        raise ValueError(f"the current camera has no {name} (wait for the next snapshot, or update the mod)")
    return float(v)


def _view_follow(cam: dict, body: dict) -> dict:
    """A view attached to a vehicle: when the camera was following one and the caller asked to keep it
    (body.attach true), store the entity and its name; recalled with follow_view instead of set_camera."""
    if not body.get("attach"):
        return {}
    ent = cam.get("follow")
    if not isinstance(ent, (int, float)) or isinstance(ent, bool) or ent <= 0:
        raise ValueError("camera is not following a vehicle")
    r = one("SELECT name FROM vehicle WHERE vehicle_id=? ORDER BY last_seen DESC LIMIT 1", (int(ent),))
    return {"follow": int(ent), "follow_name": (r["name"] if r else None)}


def api_views(q: dict) -> dict:
    key = _game_key()
    return {"game": key, "views": _views_load().get(key, []) if key else [], "max": VIEWS_MAX}


def edit_views(body: dict) -> dict:
    """POST /api/views: {action: add|update|rename|delete|move, ...}. Returns the new list."""
    key = _game_key()
    if not key:
        raise ValueError("no game in the database yet")
    action = str(body.get("action", ""))
    with _views_lock:
        store = _views_load()
        views = [v for v in store.get(key, []) if isinstance(v, dict)]
        vid = body.get("id")
        idx = next((i for i, v in enumerate(views) if v.get("id") == vid), None)
        if action == "add":
            if len(views) >= VIEWS_MAX:
                raise ValueError(f"at most {VIEWS_MAX} views")
            cam = body.get("camera") or {}
            name = str(body.get("name") or "").strip()[:VIEWS_NAME_MAX] or f"View {len(views) + 1}"
            views.append({"id": max([v.get("id", 0) for v in views] + [0]) + 1, "name": name,
                          **{k: _view_num(cam.get(k), k) for k in ("x", "y", "dist", "angle", "pitch")}, **_view_follow(cam, body)})
        elif idx is None:
            raise ValueError("unknown view")
        elif action == "update":  # overwrite the camera, keep the name
            cam = body.get("camera") or {}
            views[idx].update({k: _view_num(cam.get(k), k) for k in ("x", "y", "dist", "angle", "pitch")})
            views[idx].pop("follow", None); views[idx].pop("follow_name", None)
            views[idx].update(_view_follow(cam, body))
        elif action == "rename":
            name = str(body.get("name") or "").strip()[:VIEWS_NAME_MAX]
            if not name:
                raise ValueError("empty name")
            views[idx]["name"] = name
        elif action == "delete":
            views.pop(idx)
        elif action == "move":  # delta -1 / +1 in the list (= the Shift+N slot)
            j = idx + (1 if body.get("delta", 0) > 0 else -1)
            if 0 <= j < len(views):
                views[idx], views[j] = views[j], views[idx]
        else:
            raise ValueError(f"unknown action: {action}")
        store[key] = views
        _views_save(store)
    return {"game": key, "views": views, "max": VIEWS_MAX}


# ---------------------------------------------------------------- savegames: list, backup, restore
# db/backups/tf3-dashboard-<label>-<stamp>.zip = { tf3_dashboard.db (consistent copy via the SQLite backup API),
# camera_views.json, manifest.json }. Restore: the camera views are merged at once (per game key); the database copy
# is written to db/restore_pending.db and swapped in by the collector at its next start (it owns the live file).
BACKUP_DIR_NAME = "backups"
RESTORE_PENDING = "restore_pending.db"
_backup_lock = threading.Lock()


def _backup_dir() -> Path:
    return DB_PATH.parent / BACKUP_DIR_NAME


def _safe_name(s: str) -> str:
    return "".join(ch if ch.isalnum() or ch in "-_." else "_" for ch in s)[:40].strip("_") or "game"


def api_games(q: dict) -> dict:
    """Savegames known to the database (label, dates seen, game date, reloads) and the backups on disk."""
    games = []
    if DB_PATH.exists():
        try:
            # the three last columns are added by the collector (migration); an older database has none of them
            have = {r["name"] for r in rows("PRAGMA table_info(game)")}
            opt = ", ".join(f"g.{c}" if c in have else f"NULL AS {c}" for c in ("label", "last_game_day", "reloads"))
            games = rows(f"""SELECT g.game_id, g.key, g.first_seen, g.last_seen, g.lang, {opt},
                                   (SELECT COUNT(*) FROM snapshot s WHERE s.game_id=g.game_id) snapshots,
                                   (SELECT MIN(real_time) FROM snapshot s WHERE s.game_id=g.game_id) oldest,
                                   (SELECT COUNT(*) FROM vehicle v WHERE v.game_id=g.game_id) vehicles,
                                   (SELECT COUNT(*) FROM line l WHERE l.game_id=g.game_id AND l.gone IS NULL) lines
                            FROM game g ORDER BY g.last_seen DESC""")
        except sqlite3.Error:
            games = []
    views = _views_load()
    for gm in games:
        try:
            gm["reloads"] = json.loads(gm["reloads"]) if gm.get("reloads") else []
        except ValueError:
            gm["reloads"] = []
        gm["views"] = len(views.get(gm["key"], []))
    cur = _game_key()
    backups = []
    bd = _backup_dir()
    if bd.is_dir():
        for p in sorted(bd.glob("*.zip"), key=lambda x: x.stat().st_mtime, reverse=True):
            item = {"file": p.name, "size": p.stat().st_size, "time": datetime.datetime.fromtimestamp(p.stat().st_mtime).isoformat(timespec="seconds")}
            try:
                with zipfile.ZipFile(p) as z:
                    item.update(json.loads(z.read("manifest.json").decode("utf-8")))
            except (OSError, KeyError, ValueError, zipfile.BadZipFile):
                item["bad"] = True
            backups.append(item)
    pending = (DB_PATH.parent / RESTORE_PENDING).exists()
    live = _live_state()
    latest = next((gm["key"] for gm in games if gm["game_id"] == live["latest_gid"]), None)
    # current = the save the pages show; latest = the save the game last wrote; selectable while the game is closed
    forget = []
    fp = DB_PATH.parent / FORGET_PENDING
    if fp.exists():
        try:
            forget = list(json.loads(fp.read_text(encoding="utf-8")).get("keys") or [])
        except (OSError, ValueError):
            forget = []
    return {"current": cur, "latest": latest, "selectable": not live["fresh"], "games": games, "backups": backups, "dir": str(bd),
            "restore_pending": pending, "forget_pending": forget, "db_size": _db_size()}


def make_backup(body: dict) -> dict:
    """POST /api/backup: zip the database (consistent copy) and the camera views into db/backups/."""
    if not DB_PATH.exists():
        raise ValueError("no database yet")
    with _backup_lock:
        bd = _backup_dir()
        bd.mkdir(parents=True, exist_ok=True)
        games = api_games({})["games"]
        cur = next((gm for gm in games if gm["key"] == _game_key()), None)
        label = str(body.get("label") or (cur or {}).get("label") or (cur or {}).get("key") or "game")
        stamp = datetime.datetime.now().strftime("%Y%m%d-%H%M%S")
        out = bd / f"tf3-dashboard-{_safe_name(label)}-{stamp}.zip"
        tmp_db = bd / f".backup-{stamp}.db"
        src = sqlite3.connect(f"file:{DB_PATH}?mode=ro", uri=True)
        try:
            dst = sqlite3.connect(tmp_db)
            try:
                src.backup(dst)
            finally:
                dst.close()
        finally:
            src.close()
        manifest = {"label": label, "created": datetime.datetime.now().isoformat(timespec="seconds"), "version": VERSION,
                    "games": [{"key": gm["key"], "label": gm.get("label"), "snapshots": gm["snapshots"], "last_seen": gm["last_seen"],
                               "last_game_day": gm.get("last_game_day")} for gm in games]}
        try:
            with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
                z.write(tmp_db, "tf3_dashboard.db")
                vp = _views_path()
                if vp.exists():
                    z.write(vp, "camera_views.json")
                z.writestr("manifest.json", json.dumps(manifest, ensure_ascii=False, indent=1))
        finally:
            tmp_db.unlink(missing_ok=True)
        console.say(f"backup written: {out.name} ({out.stat().st_size // 1024} KB)", "info")
        return {"file": out.name, "size": out.stat().st_size, **manifest}


def restore_backup(body: dict) -> dict:
    """POST /api/restore {file, what: views|all}: merge the camera views now; with what=all also stage the database
    copy for the collector to swap in at its next start (it must not be replaced under a running collector)."""
    name = str(body.get("file") or "")
    p = (_backup_dir() / name).resolve()
    if not name or p.parent != _backup_dir().resolve() or not p.is_file():
        raise ValueError("unknown backup")
    what = str(body.get("what") or "views")
    res = {"views_merged": 0, "db_staged": False}
    with _backup_lock, zipfile.ZipFile(p) as z:
        names = set(z.namelist())
        if "camera_views.json" in names:
            try:
                old = json.loads(z.read("camera_views.json").decode("utf-8"))
            except ValueError:
                old = {}
            with _views_lock:
                store = _views_load()
                for key, views in (old.items() if isinstance(old, dict) else []):
                    if isinstance(views, list) and views and not store.get(key):
                        store[key] = views[:VIEWS_MAX]
                        res["views_merged"] += len(store[key])
                _views_save(store)
        if what == "all" and "tf3_dashboard.db" in names:
            target = DB_PATH.parent / RESTORE_PENDING
            with z.open("tf3_dashboard.db") as src, open(target, "wb") as dst:
                shutil.copyfileobj(src, dst)
            res["db_staged"] = True
            console.say(f"database from {p.name} staged: the collector swaps it in at its next start (restart {tf3paths.launcher_name()})", "warn")
    return res


FORGET_PENDING = "forget_pending.json"


def forget_game(body: dict) -> dict:
    """POST /api/forget_game {key}: delete a recorded save. The server only reads the database, so the request is
    staged in db/forget_pending.json and the collector (owner of the file) deletes on its next loop pass, then
    compacts. Refused for the save the game is writing right now; the camera views and travellings of that save
    go too (they are the player's work, but they belong to a save he no longer wants here)."""
    key = str(body.get("key") or "")
    if not key:
        raise ValueError("no save given")
    if not one("SELECT 1 FROM game WHERE key=?", (key,)):
        raise ValueError("unknown save")
    live = _live_state()
    latest_key = None
    if live["latest_gid"] is not None:
        r = one("SELECT key FROM game WHERE game_id=?", (live["latest_gid"],))
        latest_key = r["key"] if r else None
    if live["fresh"] and key == latest_key:
        raise ValueError("this save is being played right now")
    with _backup_lock:
        target = DB_PATH.parent / FORGET_PENDING
        req = {"keys": []}
        if target.exists():
            try:
                req = json.loads(target.read_text(encoding="utf-8"))
            except (OSError, ValueError):
                req = {"keys": []}
        if key not in req["keys"]:
            req["keys"].append(key)
        target.write_text(json.dumps(req), encoding="utf-8")
    with _views_lock:
        for name in ("camera_views", "travellings"):
            store = _views_load(name)
            if key in store:
                del store[key]
                _views_save(store, name)
    with _select_lock:
        _selected_game["gid"] = None  # whatever was shown, fall back to the latest
    console.say(f"save {key} queued for deletion: the collector removes it within seconds", "warn")
    return {"queued": True}


_errlog_cache: dict = {"at": 0.0, "value": None}


def _collector_errors() -> dict | None:
    """db/collector_errors.log written in the last 24 h: {count, age_s, path}, else None. The collector appends one
    traceback per failed ingest; 0.6.1-0.6.3 filled it for three releases without anyone looking. Checked at most
    every 10 s (a stat, plus a count of 'ingest failed' lines only when the file changed)."""
    now = time.time()
    if now - _errlog_cache["at"] < 10:
        return _errlog_cache["value"]
    _errlog_cache["at"] = now
    path = DB_PATH.parent / "collector_errors.log"
    try:
        st = path.stat()
    except OSError:
        _errlog_cache["value"] = None
        return None
    age = now - st.st_mtime
    if age > 86400 or st.st_size == 0:
        _errlog_cache["value"] = None
        return None
    prev = _errlog_cache.get("sig")
    if prev != (st.st_mtime, st.st_size):
        n = 0
        try:
            with open(path, encoding="utf-8", errors="replace") as fh:
                for line in fh:
                    if line.startswith("===== "):  # one header per failed ingest (collector.py)
                        n += 1
        except OSError:
            n = 0
        _errlog_cache["sig"] = (st.st_mtime, st.st_size)
        _errlog_cache["count"] = n
    _errlog_cache["value"] = {"count": _errlog_cache.get("count", 0), "age_s": int(age), "path": str(path)}
    return _errlog_cache["value"]


def _db_size() -> dict:
    """Bytes on disk: main file + WAL (the WAL is folded in by the collector's hourly compaction)."""
    out = {"file": 0, "wal": 0}
    try:
        out["file"] = DB_PATH.stat().st_size
    except OSError:
        pass
    try:
        out["wal"] = (DB_PATH.parent / (DB_PATH.name + "-wal")).stat().st_size
    except OSError:
        pass
    return out


# the game's own soundtrack: base/content/music.zip holds 24 OGG tracks. Served straight out of the zip (one entry
# read per request, nothing extracted, nothing copied): they stay where the player's game put them. Listed under the
# "game:" prefix so the dashboard can tell them from the player's own files in music/.
_game_music: dict = {"zip": None, "tracks": None, "at": 0.0}


def game_music_zip() -> Path | None:
    if _game_music["zip"] is not None and _game_music["zip"] is not False:
        return _game_music["zip"]
    try:
        import extract_icons  # same folder: finds the game install (config.json game_dir, Steam, Epic, GOG)
        g = extract_icons.find_game()
        z = g / "base" / "content" / "music.zip" if g else None
        _game_music["zip"] = z if z and z.is_file() else False
    except Exception:  # noqa: BLE001
        _game_music["zip"] = False
    return _game_music["zip"] or None


def game_music_tracks() -> list[str]:
    if _game_music["tracks"] is not None and time.time() - _game_music["at"] < 300:
        return _game_music["tracks"]
    out: list[str] = []
    z = game_music_zip()
    if z:
        try:
            with zipfile.ZipFile(z) as zf:
                out = sorted(n for n in zf.namelist() if n.lower().endswith(".ogg"))
        except (OSError, zipfile.BadZipFile):
            out = []
    _game_music["tracks"], _game_music["at"] = out, time.time()
    return out


def api_music(q: dict) -> dict:
    """Audio for the camera travelling: the player's files in <companion>/music/ (not recursive) and the game's own
    soundtrack ("game:<entry>" names, read from the game's music.zip on demand)."""
    tracks = []
    if MUSIC_DIR.is_dir():
        tracks = sorted(p.name for p in MUSIC_DIR.iterdir() if p.is_file() and p.suffix.lower() in MUSIC_EXT)
    game = ["game:" + n for n in game_music_tracks()]
    return {"dir": str(MUSIC_DIR), "tracks": tracks, "game": game}


def api_diag(q: dict) -> dict:
    """Why is the dashboard empty? Where the game's export is looked for, whether live.lua is there and how old it
    is, what the database holds. Shown by the dashboard on its empty screen; also handy to paste in a bug report."""
    d = tf3paths.diag(CMD_DIR if CMD_DIR and CMD_DIR.is_dir() else None, DB_PATH)
    d["version"] = VERSION
    d["db"] = str(DB_PATH)
    d["db_exists"] = DB_PATH.exists()
    d["snapshots"] = 0
    d["last_snapshot_age_s"] = None
    if d["db_exists"]:
        try:
            r = one("SELECT COUNT(*) n, MAX(received_at) last FROM snapshot")
            d["snapshots"] = (r or {}).get("n") or 0
            last = (r or {}).get("last")
            if last:
                dt = datetime.datetime.fromisoformat(last)
                d["last_snapshot_age_s"] = max(0.0, (datetime.datetime.now() - dt).total_seconds())
        except sqlite3.Error as e:
            d["db_error"] = str(e)
    return d


ROUTES = {
    "/api/overview": api_overview, "/api/vehicle_needs": api_vehicle_needs, "/api/cost": api_cost, "/api/finance": api_finance, "/api/journal": api_journal, "/api/alerts": api_alerts, "/api/lines": api_lines,
    "/api/line_history": api_line_history, "/api/vehicles": api_vehicles, "/api/fleet": api_fleet, "/api/vehicle_history": api_vehicle_history, "/api/towns": api_towns,
    "/api/town_history": api_town_history, "/api/industries": api_industries, "/api/supply_chain": api_supply_chain, "/api/industry_history": api_industry_history, "/api/stations": api_stations,
    "/api/station_history": api_station_history, "/api/depots": api_depots, "/api/map": api_map, "/api/map_cargo": api_map_cargo, "/api/geo": api_geo, "/api/heightmap": api_heightmap, "/api/line_paths": api_line_paths, "/api/distance": api_distance, "/api/travellings": api_travellings, "/api/diag": api_diag, "/api/views": api_views,
    "/api/games": api_games, "/api/music": api_music, "/api/models": api_models, "/api/line_finance": api_line_finance,
    "/api/auto_buy": api_auto_buy, "/api/auto_sell": api_auto_sell,
}

POST_MAX_BYTES = 2 * 1024 * 1024  # request body limit; a line tour with its whole ground track stays well below

MIME = {".html": "text/html; charset=utf-8", ".js": "application/javascript; charset=utf-8", ".css": "text/css; charset=utf-8",
        ".svg": "image/svg+xml", ".png": "image/png", ".ico": "image/x-icon"}


class Handler(BaseHTTPRequestHandler):
    def log_message(self, fmt, *args):
        # the default handler logs every request; here only failed ones (4xx/5xx). Pages, static files, icons and
        # polling stay silent; commands sent to the game are logged in do_POST where the command name is known
        req = str(args[0]) if args else ""
        code = str(args[1]) if len(args) > 1 else ""
        # browsers probe these on their own (Chrome/Edge DevTools, favicon): not an error of ours
        if code == "404" and (" /.well-known/" in req or " /favicon.ico " in req):
            return
        if code[:1] in ("4", "5"):
            console.say(f"{code} {req}", "warn" if code == "404" else "error")

    def log_error(self, fmt, *args):  # routed through log_message already (4xx/5xx)
        pass

    def handle(self):
        try:
            super().handle()
        except (ConnectionAbortedError, ConnectionResetError, BrokenPipeError):
            pass

    def _send(self, code: int, body: bytes, ctype: str):
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)

    @staticmethod
    def _local_authority(netloc: str) -> bool:
        """'host[:port]' names this server: an allowed host name and our port (80 when the port is left out)."""
        try:
            p = urlparse("//" + netloc)
            host, port = (p.hostname or "").lower(), p.port or 80
        except ValueError:
            return False
        return host in ALLOWED_HOSTS and port == SERVER_PORT

    def _host_ok(self) -> bool:
        """Refuse a request whose Host header names another site (DNS rebinding). Browsers always send it; a client
        without one (HTTP/1.0 script) is not a browser and cannot be steered by a web page."""
        host = self.headers.get("Host")
        if host is None or self._local_authority(host):
            return True
        self._send(403, b"forbidden host", "text/plain")
        return False

    def _post_ok(self) -> bool:
        """A POST from our own page only. The client address is 127.0.0.1 for any site open in the player's browser,
        so it proves nothing: Origin (sent by browsers with every POST) must be this server, and the body must be
        declared JSON, which a cross-site page cannot send without a CORS preflight this server never answers."""
        origin = self.headers.get("Origin")
        if origin is not None:
            o = urlparse(origin)
            if o.scheme != "http" or not self._local_authority(o.netloc):
                self._send(403, json.dumps({"ok": False, "error": "cross-site request refused"}).encode(), "application/json")
                return False
        if self.headers.get_content_type() != "application/json":
            self._send(415, json.dumps({"ok": False, "error": "Content-Type must be application/json"}).encode(), "application/json")
            return False
        return True

    def do_GET(self):
        if not self._host_ok():
            return
        u = urlparse(self.path)
        if u.path in ROUTES:
            try:
                data = ROUTES[u.path](parse_qs(u.query))
                self._send(200, json.dumps(data, default=str).encode("utf-8"), "application/json; charset=utf-8")
            except (ConnectionAbortedError, ConnectionResetError, BrokenPipeError):
                pass  # the browser went away mid-answer (reload, tab closed): nothing to tell anyone
            except sqlite3.OperationalError as e:
                self._send(503, json.dumps({"error": str(e)}).encode(), "application/json")
            except Exception as e:  # noqa: BLE001
                try:
                    self._send(500, json.dumps({"error": repr(e)}).encode(), "application/json")
                except OSError:
                    pass
            return
        if u.path.startswith("/height/") and u.path.endswith(".png"):
            # the terrain picture next to the database (collector output); cached for a day, the URL carries a version
            gid = u.path[8:-4]
            f = (DB_PATH.parent / f"height_{gid}.png").resolve() if gid.isdigit() else None
            if not f or not f.is_file():
                self._send(404, b"not found", "text/plain")
                return
            self.send_response(200)
            self.send_header("Content-Type", "image/png")
            self.send_header("Content-Length", str(f.stat().st_size))
            self.send_header("Cache-Control", "max-age=86400")
            self.end_headers()
            try:
                self.wfile.write(f.read_bytes())
            except (ConnectionAbortedError, ConnectionResetError, BrokenPipeError):
                pass
            return
        if u.path.startswith("/music/"):
            # audio for the travelling, whole file (browsers cope without range requests for local files)
            from urllib.parse import unquote
            name = unquote(u.path[7:])
            if name.startswith("game:"):
                entry = name[5:]
                z = game_music_zip()
                if not z or entry not in game_music_tracks():
                    self._send(404, b"not found", "text/plain")
                    return
                with zipfile.ZipFile(z) as zf:
                    self._send(200, zf.read(entry), "audio/ogg")
                return
            f = (MUSIC_DIR / name).resolve()
            if MUSIC_DIR.resolve() not in f.parents or not f.is_file() or f.suffix.lower() not in MUSIC_EXT:
                self._send(404, b"not found", "text/plain")
                return
            self._send(200, f.read_bytes(), MUSIC_EXT[f.suffix.lower()])
            return
        path = "index.html" if u.path in ("/", "") else u.path.lstrip("/")
        f = (STATIC / path).resolve()
        if STATIC.resolve() not in f.parents or not f.is_file():
            self._send(404, b"not found", "text/plain")
            return
        self._send(200, f.read_bytes(), MIME.get(f.suffix, "application/octet-stream"))

    def do_POST(self):
        u = urlparse(self.path)
        if u.path not in ("/api/cmd", "/api/activity", "/api/views", "/api/travellings", "/api/keyframes", "/api/backup", "/api/restore", "/api/select_game", "/api/forget_game", "/api/auto_buy", "/api/auto_sell"):
            self._send(404, b"not found", "text/plain")
            return
        # local only: never accept commands from another host, nor from another site open in the local browser
        if self.client_address[0] not in ("127.0.0.1", "::1"):
            self._send(403, json.dumps({"error": "local only"}).encode(), "application/json")
            return
        if not self._host_ok() or not self._post_ok():
            return
        if u.path == "/api/activity":
            try:
                line, quiet, town = None, False, None
                try:
                    n = int(self.headers.get("Content-Length") or 0)
                    if 0 < n <= 1024:
                        body = json.loads(self.rfile.read(n) or b"{}") or {}
                        line, quiet, town = body.get("line"), body.get("quiet") is True, body.get("town")
                except (ValueError, AttributeError):
                    line, quiet, town = None, False, None
                res = write_activity(line, quiet, town)
                self._send(200, json.dumps({"ok": True, **res}).encode(), "application/json; charset=utf-8")
            except (ValueError, OSError) as e:
                self._send(200, json.dumps({"ok": False, "error": str(e)}).encode(), "application/json; charset=utf-8")
            return
        try:
            n = int(self.headers.get("Content-Length") or 0)
            if n < 0 or n > POST_MAX_BYTES:  # negative = read until the client hangs up, huge = all into memory
                raise ValueError(f"request body must be 0..{POST_MAX_BYTES} bytes")
            body = json.loads(self.rfile.read(n) or b"{}")
            if u.path in ("/api/auto_buy", "/api/auto_sell"):
                fn = set_auto_buy if u.path == "/api/auto_buy" else set_auto_sell
                res = fn(body if isinstance(body, dict) else {})
                self._send(200, json.dumps({"ok": True, **res}).encode("utf-8"), "application/json; charset=utf-8")
                return
            if u.path in ("/api/views", "/api/travellings"):
                res = (edit_views if u.path == "/api/views" else edit_travellings)(body if isinstance(body, dict) else {})
                self._send(200, json.dumps({"ok": True, **res}, ensure_ascii=False).encode("utf-8"), "application/json; charset=utf-8")
                return
            if u.path in ("/api/backup", "/api/restore", "/api/select_game", "/api/forget_game", "/api/keyframes"):
                fn = {"/api/backup": make_backup, "/api/restore": restore_backup, "/api/select_game": select_game, "/api/forget_game": forget_game, "/api/keyframes": write_keyframes}[u.path]
                res = fn(body if isinstance(body, dict) else {})
                self._send(200, json.dumps({"ok": True, **res}, ensure_ascii=False).encode("utf-8"), "application/json; charset=utf-8")
                return
            if not _live_state()["fresh"]:
                raise ValueError("the game is not running: nothing to command")
            command_name = str(body.get("cmd", ""))
            command_args = body.get("args") or {}
            res = write_command(command_name, command_args)
            if command_name in ("vehicle_buy", "vehicle_sell"):
                live = _live_state()
                if live.get("fresh") and live.get("latest_gid") is not None:
                    day = one("SELECT year,month,day FROM snapshot WHERE game_id=? ORDER BY snapshot_id DESC LIMIT 1", (live["latest_gid"],))
                    if day and all(day.get(k) is not None for k in ("year", "month", "day")):
                        _auto_vehicle_mark_action(int(live["latest_gid"]), datetime.date(int(day["year"]), int(day["month"]), int(day["day"])).toordinal(), "buy" if command_name == "vehicle_buy" else "sell")
            console.say(f"command -> game: {body.get('cmd')} {json.dumps(body.get('args') or {})}", "info")
            self._send(200, json.dumps({"ok": True, **res}).encode(), "application/json; charset=utf-8")
        except (ValueError, TypeError, zipfile.BadZipFile) as e:
            self._send(400, json.dumps({"ok": False, "error": str(e)}).encode(), "application/json; charset=utf-8")
        except sqlite3.Error as e:  # no database yet, or the collector holds it: same answer as the GET routes
            self._send(503, json.dumps({"ok": False, "error": str(e)}).encode(), "application/json; charset=utf-8")
        except OSError as e:
            self._send(500, json.dumps({"ok": False, "error": str(e)}).encode(), "application/json; charset=utf-8")


def main(argv=None) -> int:
    global DB_PATH, CMD_DIR, CMD_DISABLED, CMD_DIR_FIXED, SERVER_PORT
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--db", type=Path, default=None, help="SQLite database (default: db/tf3_dashboard.db or config.json)")
    ap.add_argument("--port", type=int, default=None, help="HTTP port (default: 8765 or config.json)")
    ap.add_argument("--host", default="127.0.0.1")
    ap.add_argument("--cmd-dir", type=Path, default=None, help="folder where the command file is written for the mod (default: the folder of the mod's live file)")
    ap.add_argument("--no-cmd", action="store_true", help="disable dashboard -> game commands")
    args = ap.parse_args(argv)
    DB_PATH = tf3paths.db_path(args.db)
    tf3paths.apply_pending_restore(DB_PATH, say=lambda m: console.say(m, "warn"))  # whichever of collector/server starts first does it
    port = tf3paths.port(args.port)
    SERVER_PORT = port
    if args.host.strip("[]") not in ("", "0.0.0.0", "::"):  # a wildcard names no host a browser would use
        ALLOWED_HOSTS.add(args.host.strip("[]").lower())
    CMD_DISABLED = bool(args.no_cmd)
    CMD_DIR_FIXED = bool(args.cmd_dir or tf3paths.load_config().get("export_dir") or os.environ.get("TF3_EXPORT_DIR"))
    CMD_DIR = None if CMD_DISABLED else tf3paths.export_dir(args.cmd_dir)
    _auto_buy_load()
    console.banner(f"TF3 Dashboard server {VERSION}", f"database: {DB_PATH}",
                   f"commands -> {'disabled' if CMD_DISABLED else CMD_DIR or '(game folder not found yet, will retry on first command)'}")
    for w in tf3paths.sync_warning(DB_PATH):
        console.say(w, "warn")
    for d in tf3paths.ensure_export_dir(args.cmd_dir):  # the game may not create its export folder itself
        console.say(f"created {d} for the game to write into", "ok")
    if not DB_PATH.exists():
        console.say("database not found yet (the collector creates it at the first snapshot)", "wait")
    try:
        srv = ThreadingHTTPServer((args.host, port), Handler)
    except OSError as e:
        console.say(f"cannot listen on port {port}: {e}", "error")
        return 1
    console.say(f"open http://{args.host}:{port}/ in your browser (full screen on the second monitor: F11)", "ok")
    global _AUTO_BUY_THREAD_STARTED
    if not _AUTO_BUY_THREAD_STARTED:
        threading.Thread(target=_auto_buy_worker, name="auto-vehicle-buy", daemon=True).start()
        _AUTO_BUY_THREAD_STARTED = True
    try:
        srv.serve_forever()
    except KeyboardInterrupt:
        pass
    return 0


if __name__ == "__main__":
    sys.exit(main())
