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

VERSION = "0.20.1"  # companion version (semver); build_release.py reads this line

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





def api_freight_advisor(q: dict) -> dict:
    """Direct A-B rail freight suggestions, based on the latest cargo, town and vehicle exports."""
    gid = _gid()
    if gid < 0:
        return {"recommendations": [], "sell": [], "summary": {"routes": 0, "sell": 0}, "empty": True}

    def latest_sid(table: str) -> int:
        r = one(f"SELECT MAX(x.snapshot_id) sid FROM {table} x JOIN snapshot s USING(snapshot_id) WHERE s.game_id=?", (gid,))
        return int(r["sid"]) if r and r["sid"] is not None else -1

    industry_sid = latest_sid("industry_cargo")
    town_sid = latest_sid("town_supply")
    vehicle_sid = latest_sid("vehicle_state")
    if industry_sid < 0:
        return {"recommendations": [], "sell": [], "summary": {"routes": 0, "sell": 0}, "empty": True}

    def parse_json(value):
        try:
            return json.loads(value) if value else {}
        except (TypeError, ValueError, json.JSONDecodeError):
            return {}

    industries = rows("""SELECT industry_id, name, stock_list, is_warehouse
                         FROM industry WHERE game_id=? AND gone IS NULL""", (gid,))
    ind_by_id = {int(x["industry_id"]): x for x in industries}
    warehouses_by_name = {}
    stock_list_to_industry = {}
    for ind in industries:
        if ind.get("name"):
            if ind.get("is_warehouse"):
                warehouses_by_name.setdefault(ind["name"], []).append(ind)
        if ind.get("stock_list") is not None:
            stock_list_to_industry[int(ind["stock_list"])] = ind

    # A same-name warehouse is the rail-side transfer point: never count the original industry's pile as well.
    redirected = {name for name in warehouses_by_name}
    source_rows = rows("""SELECT ic.industry_id, ic.cargo_id, ic.stock, ic.capacity, ct.name cargo, ct.key cargo_key
                          FROM industry_cargo ic
                          LEFT JOIN cargo_type ct ON ct.game_id=? AND ct.cargo_id=ic.cargo_id
                          WHERE ic.snapshot_id=? AND ic.direction='out' AND COALESCE(ic.capacity,0)>0""",
                       (gid, industry_sid))
    sources = []
    source_output_pairs = set()
    for r in source_rows:
        ind = ind_by_id.get(int(r["industry_id"]))
        if ind and (ind.get("is_warehouse") or ind.get("name") not in redirected):
            source_output_pairs.add((int(ind["industry_id"]), int(r["cargo_id"])))
        if not ind or (not ind.get("is_warehouse") and ind.get("name") in redirected):
            continue
        stock, cap = int(r.get("stock") or 0), int(r.get("capacity") or 0)
        if stock <= 0 or cap <= 0:
            continue
        sources.append({"id": int(ind["industry_id"]), "name": ind.get("name") or f"#{ind['industry_id']}",
                        "is_warehouse": bool(ind.get("is_warehouse")), "cargo_id": int(r["cargo_id"]),
                        "cargo": r.get("cargo") or r.get("cargo_key") or str(r["cargo_id"]),
                        "cargo_key": r.get("cargo_key"), "stock": stock, "capacity": cap,
                        "fill": stock / cap})

    # Industry destinations: input pile free space is the hard receiving limit.
    dest_rows = rows("""SELECT ic.industry_id, ic.cargo_id, ic.stock, ic.capacity, ct.name cargo, ct.key cargo_key
                        FROM industry_cargo ic
                        LEFT JOIN cargo_type ct ON ct.game_id=? AND ct.cargo_id=ic.cargo_id
                        WHERE ic.snapshot_id=? AND ic.direction='in' AND COALESCE(ic.capacity,0)>0""",
                     (gid, industry_sid))
    industry_dest = {}
    industry_dest_blocked = {}
    industry_input_pairs = set()
    for r in dest_rows:
        ind = ind_by_id.get(int(r["industry_id"]))
        if not ind or ind.get("is_warehouse"):
            continue
        industry_input_pairs.add((int(r["industry_id"]), int(r["cargo_id"])))
        cap, stock = int(r.get("capacity") or 0), int(r.get("stock") or 0)
        key = (int(r["industry_id"]), int(r["cargo_id"]))
        dest_info = {"id": key[0], "name": ind.get("name") or f"#{key[0]}", "kind": "industry",
                     "cargo_id": key[1], "cargo": r.get("cargo") or r.get("cargo_key") or str(key[1]),
                     "stock": stock, "capacity": cap, "room": max(0, cap - stock)}
        if cap <= stock:
            industry_dest_blocked[key] = dest_info
            continue
        industry_dest[key] = dest_info

    # Town demand uses the same supplied / needed values as the game's town window.
    town_rows = rows("""SELECT ts.town_id, ts.cargo_id, SUM(ts.v1) supplied, SUM(ts.v2) needed,
                               ct.name cargo, ct.key cargo_key, t.name town_name
                        FROM town_supply ts
                        JOIN town t ON t.game_id=? AND t.town_id=ts.town_id
                        LEFT JOIN cargo_type ct ON ct.game_id=? AND ct.cargo_id=ts.cargo_id
                        WHERE ts.snapshot_id=? AND ts.land_use=0
                        GROUP BY ts.town_id, ts.cargo_id""", (gid, gid, town_sid))
    town_names = {int(r["town_id"]): r["name"] for r in rows("SELECT town_id, name FROM town WHERE game_id=?", (gid,))}
    town_dest = {}
    town_dest_blocked = {}
    town_demand_pairs = set()
    for r in town_rows:
        supplied, needed = float(r.get("supplied") or 0), float(r.get("needed") or 0)
        if needed > 0:
            town_demand_pairs.add((int(r["town_id"]), int(r["cargo_id"])))
        gap = max(0, math.ceil(needed - supplied))
        key = (int(r["town_id"]), int(r["cargo_id"]))
        dest_info = {"id": key[0], "name": r.get("town_name") or f"Town #{key[0]}", "kind": "town",
                     "cargo_id": key[1], "cargo": r.get("cargo") or r.get("cargo_key") or str(key[1]),
                     "stock": supplied, "capacity": needed, "room": gap, "supplied": supplied, "needed": needed}
        if gap <= 0:
            town_dest_blocked[key] = dest_info
            continue
        town_dest[key] = dest_info

    # The source station catchment links a line's terminal to the actual stock-list entity, not its display name.
    has_catch = "catch" in {r["name"] for r in rows("PRAGMA table_info(station)")}
    station_rows = rows(f"""SELECT station_group, town_id, name, {"catch" if has_catch else "NULL AS catch"}
                            FROM station WHERE game_id=? AND gone IS NULL AND station_group IS NOT NULL""", (gid,))
    group_sources, group_towns = {}, {}
    for st in station_rows:
        group = int(st["station_group"])
        if st.get("town_id") is not None:
            group_towns.setdefault(group, set()).add(int(st["town_id"]))
        for ent in parse_json(st.get("catch")) if isinstance(parse_json(st.get("catch")), list) else []:
            if not isinstance(ent, dict) or ent.get("stock_list") is None:
                continue
            ind = stock_list_to_industry.get(int(ent["stock_list"]))
            if ind:
                group_sources.setdefault(group, set()).add(int(ind["industry_id"]))

    # Export Hub destinations are emergency overflow outlets: only use them when
    # the source industry's outgoing stock is strictly above 90% full.
    export_hub_station_groups = {
        int(st["station_group"]) for st in station_rows
        if st.get("station_group") is not None
        and "export hub" in str(st.get("name") or "").casefold()
    }
    export_hub_industry_ids = {
        industry_id
        for group in export_hub_station_groups
        for industry_id in group_sources.get(group, set())
        if "export hub" in str(ind_by_id.get(industry_id, {}).get("name") or "").casefold()
    }

    # A line is relevant only when it is a direct two-terminal rail line with at least one train assigned.
    line_rows = rows("""SELECT l.line_id, l.name, ls.stop_index, ls.station_group, ls.name stop_name,
                               vs.vehicle_id, vs.state, vs.stop_index vehicle_stop, vs.no_path, vs.load, vs.cargo,
                               v.name vehicle_name, v.carrier, v.capacities
                        FROM line l
                        JOIN line_stop ls ON ls.game_id=l.game_id AND ls.line_id=l.line_id AND ls.gone IS NULL
                        JOIN vehicle_state vs ON vs.line_id=l.line_id AND vs.snapshot_id=?
                        JOIN vehicle v ON v.game_id=l.game_id AND v.vehicle_id=vs.vehicle_id AND v.carrier='RAIL'
                        WHERE l.game_id=? AND l.gone IS NULL
                        ORDER BY l.line_id, ls.stop_index""", (vehicle_sid, gid)) if vehicle_sid >= 0 else []
    by_line = {}
    for r in line_rows:
        by_line.setdefault(int(r["line_id"]), {"name": r.get("name"), "stops": {}, "vehicles": {}})
        by_line[int(r["line_id"])]["stops"][int(r["stop_index"])] = {
            "group": int(r["station_group"]) if r.get("station_group") is not None else None,
            "name": r.get("stop_name")}
        by_line[int(r["line_id"])]["vehicles"][int(r["vehicle_id"])] = r

    line_cargo_sid = latest_sid("line_capacity")
    line_cargo_rows = rows("SELECT line_id, cargo_id, capacity FROM line_capacity WHERE snapshot_id=?", (line_cargo_sid,)) if line_cargo_sid >= 0 else []
    line_cargo = {}
    for lc in line_cargo_rows:
        if float(lc.get("capacity") or 0) > 0:
            line_cargo.setdefault(int(lc["line_id"]), set()).add(int(lc["cargo_id"]))

    # line_stop.stop_index is exported 1-based (Lua ipairs); TransportVehicle.stopIndex is 0-based.
    active = {}
    max_train_capacity = {}
    # Use the largest complete train consist capacity available in the save, even before a rail line exists.
    for fleet_row in rows("SELECT capacities FROM vehicle WHERE game_id=? AND carrier='RAIL'", (gid,)):
        for cid, amount in parse_json(fleet_row.get("capacities")).items():
            try:
                cid_i, amount_i = int(cid), int(amount or 0)
            except (TypeError, ValueError):
                continue
            if amount_i > 0:
                max_train_capacity[cid_i] = max(max_train_capacity.get(cid_i, 0), amount_i)
    for lid, line in by_line.items():
        stops = line["stops"]
        if len(stops) != 2 or 1 not in stops or 2 not in stops:
            continue
        a, b = stops[1]["group"], stops[2]["group"]
        if a is None or b is None:
            continue
        for direction, src_group, dst_group in ((1, a, b), (2, b, a)):
            src_ids = group_sources.get(src_group, set())
            dst_ids = group_sources.get(dst_group, set())
            dst_towns = group_towns.get(dst_group, set())
            for vehicle in line["vehicles"].values():
                caps = parse_json(vehicle.get("capacities"))
                for cid, amount in caps.items():
                    try:
                        cid_i, amount_i = int(cid), int(amount or 0)
                    except (TypeError, ValueError):
                        continue
                    if amount_i > 0:
                        max_train_capacity[cid_i] = max(max_train_capacity.get(cid_i, 0), amount_i)
            # Line capacity is authoritative. Vehicle capacity maps can list
            # every cargo type a consist could theoretically carry, not what this
            # particular line is configured to transport. If line metadata is
            # unavailable, infer support only from cargo actually on board.
            supported = set(line_cargo.get(lid, set()))
            if not supported:
                for vehicle in line["vehicles"].values():
                    for cid, amount in parse_json(vehicle.get("cargo")).items():
                        try:
                            if int(amount or 0) > 0:
                                supported.add(int(cid))
                        except (TypeError, ValueError):
                            pass
            route_info = {"line_id": lid, "line_name": line["name"], "vehicles": line["vehicles"], "cargo_ids": supported}
            for src_id in src_ids:
                for dst_id in dst_ids:
                    if src_id == dst_id:
                        continue
                    active.setdefault((src_id, dst_id), []).append(route_info)
                for town_id in dst_towns:
                    active.setdefault((src_id, ("town", town_id)), []).append(route_info)

    # Count each loaded train once per destination/cargo, even if several source stockpiles share its origin station.
    cargo_names = {int(x["cargo_id"]): x.get("name") or x.get("key") or str(x["cargo_id"])
                    for x in rows("SELECT cargo_id, name, key FROM cargo_type WHERE game_id=?", (gid,))}
    in_transit = {}  # destination-wide: physical receiving capacity
    in_transit_by_source_dest = {}  # source + destination: reporting per freight pair
    in_transit_by_route = {}
    in_progress = []
    seen_transit = set()
    seen_progress = set()
    for (src_id, dest_key), routes in active.items():
        for route in routes:
            stops = by_line[route["line_id"]]["stops"]
            for vid, vehicle in route["vehicles"].items():
                raw = parse_json(vehicle.get("cargo"))
                try:
                    current_stop = int(vehicle.get("vehicle_stop") or 0)
                except (TypeError, ValueError):
                    current_stop = 0
                next_stop = 1 - current_stop if current_stop in (0, 1) else None
                if next_stop is None:
                    continue
                source_group = stops[current_stop + 1]["group"]
                dest_group = stops[next_stop + 1]["group"]
                if src_id not in group_sources.get(source_group, set()):
                    continue
                dest_matches = (dest_key[0] == "town" and dest_key[1] in group_towns.get(dest_group, set())) if isinstance(dest_key, tuple) else dest_key in group_sources.get(dest_group, set())
                if not dest_matches:
                    continue
                for cid, amount in raw.items():
                    try:
                        cid_i = int(cid)
                        quantity_on_board = max(0, int(amount or 0))
                    except (TypeError, ValueError):
                        continue
                    if cid_i not in route["cargo_ids"] or quantity_on_board <= 0:
                        continue
                    seen_key = (route["line_id"], vid, dest_key, cid_i)
                    if seen_key in seen_transit:
                        continue
                    seen_transit.add(seen_key)
                    key = (dest_key, cid_i)
                    in_transit[key] = in_transit.get(key, 0) + quantity_on_board
                    source_dest_key = (src_id, dest_key, cid_i)
                    in_transit_by_source_dest[source_dest_key] = in_transit_by_source_dest.get(source_dest_key, 0) + quantity_on_board
                    route_key = (route["line_id"], dest_key, cid_i)
                    in_transit_by_route[route_key] = in_transit_by_route.get(route_key, 0) + quantity_on_board
                    state = str(vehicle.get("state") or "UNKNOWN")
                    try:
                        speed = float(vehicle.get("speed_ms") or 0)
                    except (TypeError, ValueError):
                        speed = 0.0
                    if state == "EN_ROUTE" and speed > 0:
                        status = "Úton a célállomás felé"
                    elif state == "EN_ROUTE":
                        status = "Úton, jelenleg áll"
                    elif state == "AT_TERMINAL":
                        status = "Terminálon, rakomány várakozik"
                    elif state == "IN_DEPOT":
                        status = "Depóban"
                    else:
                        status = f"Állapot: {state}"
                    destination_name = (town_names.get(dest_key[1]) if isinstance(dest_key, tuple)
                                        else ind_by_id.get(dest_key, {}).get("name"))
                    cargo_name = cargo_names.get(cid_i, str(cid_i))
                    matching_sources = sorted(
                        ind_by_id.get(sid, {}).get("name") or f"#{sid}"
                        for sid in group_sources.get(source_group, set())
                        if (sid, cid_i) in source_output_pairs
                    )
                    source_name = " / ".join(matching_sources) if matching_sources else (ind_by_id.get(src_id, {}).get("name") or f"#{src_id}")
                    try:
                        vehicle_id = int(vid)
                    except (TypeError, ValueError):
                        vehicle_id = str(vid)
                    # A station group can contain several industry/warehouse aliases.
                    # They describe one physical delivery, so show a loaded train/cargo only once.
                    progress_key = (route["line_id"], vehicle_id, cid_i)
                    if progress_key not in seen_progress:
                        seen_progress.add(progress_key)
                        stop_destination_name = stops[next_stop + 1].get("name")
                        in_progress.append({
                            "vehicle_id": vehicle_id, "vehicle": str(vehicle.get("vehicle_name") or f"#{vid}"),
                            "line_id": route["line_id"], "line": str(route["line_name"]),
                            "source": str(source_name),
                            "destination": str(stop_destination_name or destination_name or "Ismeretlen cél"),
                            "cargo": str(cargo_name), "cargo_id": cid_i, "quantity": quantity_on_board,
                            "state": state, "speed_ms": speed, "status": status,
                        })
    in_progress.sort(key=lambda x: (x["line"].casefold(), x["vehicle"].casefold(), x["cargo"].casefold()))

    # Informational warning: a relevant train has left the source terminal with no cargo.
    empty_departures = []
    seen_empty_departures = set()
    for (src_id, dest_key), routes in active.items():
        source_cargo_ids = {int(x["cargo_id"]) for x in sources if int(x["id"]) == int(src_id)}
        for route in routes:
            stops = by_line[route["line_id"]]["stops"]
            supported = source_cargo_ids.intersection(route["cargo_ids"]) if route["cargo_ids"] else (
                source_cargo_ids if len(source_cargo_ids) == 1 else set()
            )
            if not supported:
                continue
            for vid, vehicle in route["vehicles"].items():
                if str(vehicle.get("state") or "") != "EN_ROUTE":
                    continue
                try:
                    if int(vehicle.get("load") or 0) != 0:
                        continue
                    current_stop = int(vehicle.get("vehicle_stop"))
                except (TypeError, ValueError):
                    continue
                if current_stop not in (0, 1):
                    continue
                source_group = stops[current_stop + 1]["group"]
                dest_group = stops[(1 - current_stop) + 1]["group"]
                if src_id not in group_sources.get(source_group, set()):
                    continue
                destination_matches = (
                    dest_key[1] in group_towns.get(dest_group, set())
                    if isinstance(dest_key, tuple)
                    else dest_key in group_sources.get(dest_group, set())
                )
                if not destination_matches:
                    continue
                key = (route["line_id"], int(vid), int(src_id), str(dest_key))
                if key in seen_empty_departures:
                    continue
                seen_empty_departures.add(key)
                source_name = ind_by_id.get(src_id, {}).get("name") or f"#{src_id}"
                destination_name = stops[(1 - current_stop) + 1].get("name") or (
                    town_names.get(dest_key[1]) if isinstance(dest_key, tuple)
                    else ind_by_id.get(dest_key, {}).get("name")
                ) or "Ismeretlen cél"
                empty_departures.append({
                    "vehicle_id": int(vid), "vehicle": str(vehicle.get("vehicle_name") or f"#{vid}"),
                    "line_id": route["line_id"], "line": str(route["line_name"]),
                    "source": str(source_name), "destination": str(destination_name),
                    "cargo": ", ".join(cargo_names.get(cid, str(cid)) for cid in sorted(supported)),
                    "status": "Üresen elindult a feladótól"
                })
    empty_departures.sort(key=lambda x: (x["line"].casefold(), x["vehicle"].casefold()))

    # Reserve destination space for cargo already in transit and for compatible active train capacity.
    active_capacity_by_pair = {}
    reserved_capacity_by_dest = {}
    reserved_routes = set()
    for (src_id, dest_key), routes in active.items():
        for route in routes:
            for cid in route["cargo_ids"]:
                try:
                    cid_i = int(cid)
                except (TypeError, ValueError):
                    continue
                capacity = sum(int(parse_json(v.get("capacities")).get(str(cid_i), 0) or 0)
                               for v in route["vehicles"].values())
                if capacity <= 0:
                    continue
                unused_capacity = max(0, capacity - in_transit_by_route.get((route["line_id"], dest_key, cid_i), 0))
                pair_key = (src_id, dest_key, cid_i)
                active_capacity_by_pair[pair_key] = active_capacity_by_pair.get(pair_key, 0) + unused_capacity
                reserve_key = (route["line_id"], dest_key, cid_i)
                if reserve_key not in reserved_routes:
                    reserved_routes.add(reserve_key)
                    key = (dest_key, cid_i)
                    reserved_capacity_by_dest[key] = reserved_capacity_by_dest.get(key, 0) + unused_capacity

    remaining_dest_room = {}
    for dest in industry_dest.values():
        key = (dest["id"], dest["cargo_id"])
        remaining_dest_room[key] = max(0, int(dest["room"]) - in_transit.get(key, 0) - reserved_capacity_by_dest.get(key, 0))
    for dest in town_dest.values():
        key = (("town", dest["id"]), dest["cargo_id"])
        remaining_dest_room[key] = max(0, int(dest["room"]) - in_transit.get(key, 0) - reserved_capacity_by_dest.get(key, 0))

    # Suggest selling a train once it is empty and its previous loaded trip carried
    # cargo compatible with this source/destination route. Do not require a particular
    # vehicle state or that its current stop is the destination: exports can capture the
    # train after it has already departed the unloading terminal.
    sell = []
    if vehicle_sid >= 0:
        for (src_id, dest_key), routes in active.items():
            for route in routes:
                for vid, v in route["vehicles"].items():
                    if int(v.get("load") or 0) != 0:
                        continue
                    prior_load = one("""SELECT vs.cargo FROM vehicle_state vs
                                         JOIN snapshot s USING(snapshot_id)
                                         WHERE vs.vehicle_id=? AND s.game_id=? AND vs.snapshot_id<? AND COALESCE(vs.load,0)>0
                                         ORDER BY vs.snapshot_id DESC LIMIT 1""", (vid, gid, vehicle_sid))
                    if not prior_load:
                        continue
                    carried = parse_json(prior_load.get("cargo"))
                    carried_ids = set()
                    for cid, amount in carried.items():
                        try:
                            if int(amount or 0) > 0:
                                carried_ids.add(int(cid))
                        except (TypeError, ValueError):
                            pass
                    delivered = [cid for cid in carried_ids
                                 if cid in route["cargo_ids"] and (src_id, cid) in source_output_pairs
                                 and ((dest_key[0] == "town" and (dest_key[1], cid) in town_demand_pairs)
                                      if isinstance(dest_key, tuple) else (dest_key, cid) in industry_input_pairs)]
                    if not delivered:
                        continue
                    item = {"vehicle_id": vid, "vehicle": v.get("vehicle_name") or f"#{vid}",
                            "line_id": route["line_id"], "line": route["line_name"],
                            "source": ind_by_id.get(src_id, {}).get("name") or f"#{src_id}",
                            "destination": town_names.get(dest_key[1]) if isinstance(dest_key, tuple) else ind_by_id.get(dest_key, {}).get("name")}
                    sell.append(item)

    recommendations = []
    excluded = []
    targets_per_source = {}
    for src in sources:
        # Export Hubs are emergency outlets, not ordinary targets; they must not
        # lower the minimum shipment threshold for regular destinations.
        targets_per_source[src["id"]] = sum(
            1 for d in industry_dest.values()
            if d["cargo_id"] == src["cargo_id"] and d["id"] not in export_hub_industry_ids
        ) + sum(1 for d in town_dest.values() if d["cargo_id"] == src["cargo_id"])
    # Reserve source stock for trains already committed to collect it. A train counts
    # while it is approaching the source terminal, or is stopped at that terminal
    # waiting to load. Its remaining cargo capacity is no longer available to other
    # destination recommendations for the same source/cargo.
    reserved_source_stock = {}
    seen_source_reservations = set()
    source_cargo_ids_by_id = {}
    for src in sources:
        source_cargo_ids_by_id.setdefault(int(src["id"]), set()).add(int(src["cargo_id"]))
    for (src_id, dest_key), routes in active.items():
        source_cargo_ids = source_cargo_ids_by_id.get(int(src_id), set())
        if not source_cargo_ids:
            continue
        for route in routes:
            stops = by_line[route["line_id"]]["stops"]
            route_cargo_ids = set(route["cargo_ids"])
            # Only reserve a commodity when the line's exported cargo support identifies it.
            # If no cargo metadata exists, a single-output source remains unambiguous.
            reservable_cargo_ids = source_cargo_ids.intersection(route_cargo_ids)
            if not route_cargo_ids and len(source_cargo_ids) == 1:
                reservable_cargo_ids = set(source_cargo_ids)
            if not reservable_cargo_ids:
                continue
            for vid, vehicle in route["vehicles"].items():
                try:
                    target_stop = int(vehicle.get("vehicle_stop"))
                except (TypeError, ValueError):
                    target_stop = -1
                state = vehicle.get("state") or "UNKNOWN"
                target_group = stops[target_stop + 1]["group"] if target_stop in (0, 1) else None
                at_or_heading_to_source = (
                    target_group is not None
                    and src_id in group_sources.get(target_group, set())
                    and state in ("EN_ROUTE", "IN_DEPOT", "AT_TERMINAL")
                )
                raw_cargo = parse_json(vehicle.get("cargo"))
                if not isinstance(raw_cargo, dict):
                    raw_cargo = {}
                capacities = parse_json(vehicle.get("capacities"))
                if not isinstance(capacities, dict):
                    capacities = {}
                load = int(vehicle.get("load") or 0)
                for cargo_id in reservable_cargo_ids:
                    missing_source_capacity = str(cargo_id) not in capacities
                    # A train that already carries another commodity is not going to
                    # collect this source cargo. Multi-cargo line metadata can include
                    # several supported types, so only the cargo actually on board
                    # may reserve stock once the train has a non-empty load.
                    try:
                        loaded = max(0, int(raw_cargo.get(str(cargo_id), 0) or 0))
                    except (TypeError, ValueError):
                        loaded = 0
                    if load > 0 and loaded <= 0:
                        continue
                    # Missing cargo-capacity metadata is not evidence that an empty train
                    # is still going to collect this source. Only reserve it while the
                    # vehicle is actually approaching the source terminal or waiting there.
                    if not at_or_heading_to_source:
                        continue
                    reservation_key = (src_id, route["line_id"], int(vid), cargo_id)
                    if reservation_key in seen_source_reservations:
                        continue
                    seen_source_reservations.add(reservation_key)
                    key = (src_id, cargo_id)
                    if str(cargo_id) in capacities:
                        try:
                            capacity = max(0, int(capacities.get(str(cargo_id), 0) or 0))
                        except (TypeError, ValueError):
                            capacity = 0
                        reserved = max(0, capacity - loaded)
                    else:
                        reserved = 0 if loaded > 0 else max(0, int(next(
                            (src["stock"] for src in sources
                             if int(src["id"]) == src_id and int(src["cargo_id"]) == cargo_id),
                            0
                        ) or 0))
                    reserved_source_stock[key] = reserved_source_stock.get(key, 0) + reserved

    # If an active direct route has an empty train but the game has not exported
    # its cargo capacity yet (capacity=0 / capacities=[]), reserve the source stock
    # at source level. Use the line's known cargo support; without it, only a
    # single-output source is unambiguous.
    for (src_id, _dest_key), routes in active.items():
        source_cargo_ids = source_cargo_ids_by_id.get(int(src_id), set())
        if not source_cargo_ids:
            continue
        for route in routes:
            route_cargo_ids = set(route["cargo_ids"])
            reservable_cargo_ids = source_cargo_ids.intersection(route_cargo_ids)
            if not route_cargo_ids and len(source_cargo_ids) == 1:
                reservable_cargo_ids = set(source_cargo_ids)
            if not reservable_cargo_ids:
                continue
            stops = by_line[route["line_id"]]["stops"]
            for vehicle in route["vehicles"].values():
                try:
                    empty = int(vehicle.get("load") or 0) == 0
                except (TypeError, ValueError):
                    empty = False
                try:
                    target_stop = int(vehicle.get("vehicle_stop"))
                except (TypeError, ValueError):
                    target_stop = -1
                state = vehicle.get("state") or "UNKNOWN"
                target_group = stops[target_stop + 1]["group"] if target_stop in (0, 1) else None
                at_or_heading_to_source = (
                    target_group is not None
                    and src_id in group_sources.get(target_group, set())
                    and state in ("EN_ROUTE", "IN_DEPOT", "AT_TERMINAL")
                )
                capacities = parse_json(vehicle.get("capacities"))
                if not isinstance(capacities, dict):
                    capacities = {}
                for cargo_id in reservable_cargo_ids:
                    if str(cargo_id) not in capacities and empty and at_or_heading_to_source:
                        reserved_source_stock[(src_id, cargo_id)] = max(
                            reserved_source_stock.get((src_id, cargo_id), 0),
                            next((int(src["stock"]) for src in sources
                                  if int(src["id"]) == src_id and int(src["cargo_id"]) == cargo_id), 0)
                        )

    remaining_source_stock = {
        (src["id"], src["cargo_id"]): max(
            0, src["stock"] - reserved_source_stock.get((src["id"], src["cargo_id"]), 0)
        )
        for src in sources
    }
    # Higher source fill wins scarce destination room; within one source, prefer the least-filled destination.
    for src in sorted(sources, key=lambda x: (-x["fill"], -x["stock"], x["name"])):
        candidates = []
        for d in industry_dest.values():
            if d["cargo_id"] != src["cargo_id"] or d["id"] == src["id"]:
                continue
            candidates.append((d, d["id"]))
        for d in town_dest.values():
            if d["cargo_id"] == src["cargo_id"]:
                candidates.append((d, ("town", d["id"])))
        candidates.sort(key=lambda item: (
            (float(item[0]["stock"]) + in_transit.get((item[1], src["cargo_id"]), 0)
             + reserved_capacity_by_dest.get((item[1], src["cargo_id"]), 0)) / max(1, float(item[0]["capacity"])),
            item[0]["name"]))
        # Also show destinations that have no receiving room / no remaining town demand.
        blocked_targets = []
        blocked_targets.extend((d, d["id"]) for d in industry_dest_blocked.values()
                               if d["cargo_id"] == src["cargo_id"] and d["id"] != src["id"])
        blocked_targets.extend((d, ("town", d["id"])) for d in town_dest_blocked.values()
                               if d["cargo_id"] == src["cargo_id"])
        for blocked, blocked_key in blocked_targets:
            excluded.append({
                "source": src["name"], "destination": blocked["name"], "cargo": src["cargo"],
                "source_stock": src["stock"], "destination_room": 0, "in_transit": in_transit_by_source_dest.get((src["id"], blocked_key, src["cargo_id"]), 0),
                "active_line": None,
                "reason": ("A célipar bemenő raktára megtelt." if blocked["kind"] == "industry"
                           else "A város aktuális igénye már teljesült.")
            })
        target_count = max(1, targets_per_source.get(src["id"], 0))
        minimum = max(1, math.floor(src["capacity"] / (target_count + 1)))
        source_left_for_gate = max(0, remaining_source_stock.get((src["id"], src["cargo_id"]), 0))
        # Export Hub is a last-resort outlet: it is eligible only when every
        # ordinary industry destination for this cargo is already blocked.
        # A regular industry is considered available only if it has room, no
        # direct route is already being established, and the shipment can meet
        # the same minimum quantity used below.
        regular_industry_available = any(
            dest["kind"] == "industry"
            and dest["id"] not in export_hub_industry_ids
            and remaining_dest_room.get((dest_key, src["cargo_id"]), 0) > 0
            and not active.get((src["id"], dest_key), [])
            and (
                min(source_left_for_gate, remaining_dest_room.get((dest_key, src["cargo_id"]), 0)) >= minimum
                or (
                    0 < remaining_dest_room.get((dest_key, src["cargo_id"]), 0) < minimum
                    and source_left_for_gate >= remaining_dest_room.get((dest_key, src["cargo_id"]), 0)
                )
            )
            for dest, dest_key in candidates
        )
        for dest, dest_key in candidates:
            transit = in_transit_by_source_dest.get((src["id"], dest_key, src["cargo_id"]), 0)
            room_key = (dest_key, src["cargo_id"])
            room = remaining_dest_room.get(room_key, 0)
            if dest["id"] in export_hub_industry_ids:
                if src["fill"] <= 0.90:
                    excluded.append({
                        "source": src["name"], "destination": dest["name"], "cargo": src["cargo"],
                        "source_stock": src["stock"], "destination_room": room, "in_transit": transit,
                        "active_line": None,
                        "reason": f"Export Hub csak 90% feletti forrásraktár-telítettségnél használható (jelenleg {src['fill'] * 100:.1f}%)."
                    })
                    continue
                if regular_industry_available:
                    excluded.append({
                        "source": src["name"], "destination": dest["name"], "cargo": src["cargo"],
                        "source_stock": src["stock"], "destination_room": room, "in_transit": transit,
                        "active_line": None,
                        "reason": "Export Hub csak akkor használható, ha az összes többi ipari célpont kizárásra került."
                    })
                    continue
            # Any train already assigned to this direct A-B line means the route is
            # being established. Do not recommend another train/line while the first
            # one is still travelling to the source or waiting for its first load.
            # A route only blocks this cargo when its exported line/vehicle
            # metadata confirms that it can actually carry the source commodity.
            assigned_routes = [
                route for route in active.get((src["id"], dest_key), [])
                if src["cargo_id"] in route["cargo_ids"]
            ]
            if assigned_routes:
                excluded.append({
                    "source": src["name"], "destination": dest["name"], "cargo": src["cargo"],
                    "source_stock": src["stock"], "destination_room": room, "in_transit": transit,
                    "active_line": assigned_routes[0]["line_name"],
                    "reason": "Már van jármű a közvetlen A–B tehervonalon; megvárom, amíg megkezdi a szállítást."
                })
                continue
            routes = [route for route in assigned_routes if src["cargo_id"] in route["cargo_ids"]]
            active_capacity = active_capacity_by_pair.get((src["id"], dest_key, src["cargo_id"]), 0)
            source_left = max(0, remaining_source_stock.get((src["id"], src["cargo_id"]), 0))
            if room <= 0:
                excluded.append({
                    "source": src["name"], "destination": dest["name"], "cargo": src["cargo"],
                    "source_stock": src["stock"], "destination_room": 0, "in_transit": transit,
                    "active_line": routes[0]["line_name"] if routes else None,
                    "reason": "A célállomás szabad kapacitását már lefoglalja az úton lévő áru, a meglévő vonalak vagy egy előrébb rangsorolt fuvar."
                })
                continue
            quantity = min(source_left, room)
            # Permit a below-minimum partial shipment only when the receiving
            # destination itself is the limiting factor. Do not lower the threshold
            # just because source stock was reserved or is temporarily insufficient.
            destination_limited_partial = 0 < room < minimum and source_left >= room
            if quantity < minimum and not destination_limited_partial:
                if source_left < minimum and reserved_source_stock.get((src["id"], src["cargo_id"]), 0) > 0:
                    reason_text = "A feladó készletének egy részét már lefoglalja egy másik célállomásra elindított vonat."
                elif source_left < minimum:
                    reason_text = f"A feladó szabad készlete ({source_left}) nem éri el a minimális fuvarmennyiséget ({minimum})."
                else:
                    reason_text = f"A célállomás szabad kapacitása ({room}) nem éri el a minimális fuvarmennyiséget ({minimum})."
                excluded.append({
                    "source": src["name"], "destination": dest["name"], "cargo": src["cargo"],
                    "source_stock": src["stock"], "destination_room": room, "in_transit": transit,
                    "active_line": routes[0]["line_name"] if routes else None, "reason": reason_text
                })
                continue
            remaining_dest_room[room_key] = max(0, room - quantity)
            remaining_source_stock[(src["id"], src["cargo_id"])] = max(0, remaining_source_stock[(src["id"], src["cargo_id"])] - quantity)
            train_capacity = max_train_capacity.get(src["cargo_id"], 0)
            if train_capacity <= 0:
                train_capacity = max(1, quantity)
            train_count = max(1, math.ceil(quantity / train_capacity))
            recommendations.append({
                "source": src["name"], "source_id": src["id"], "source_kind": "warehouse" if src["is_warehouse"] else "industry",
                "source_stock": src["stock"], "source_capacity": src["capacity"], "source_fill": src["fill"],
                "destination": dest["name"], "destination_id": dest["id"], "destination_kind": dest["kind"],
                "cargo": src["cargo"], "cargo_id": src["cargo_id"], "quantity": quantity,
                "destination_stock": dest["stock"], "destination_capacity": dest["capacity"],
                "in_transit": transit, "minimum": minimum, "priority": round(src["fill"] * 100, 1),
                "train_capacity": train_capacity, "train_count": train_count,
                "active_line": routes[0]["line_name"] if routes else None,
                "active_line_id": routes[0]["line_id"] if routes else None,
                "reason": "Meglévő A–B fuvar kapacitása kevés" if routes else "Új közvetlen A–B fuvar szükséges"
            })
    recommendations.sort(key=lambda x: (-x["priority"], -x["quantity"], x["source"], x["destination"]))
    # Keep one recommendation per source/destination/cargo; multiple trainsets are represented by train_count.
    unique = {}
    for r in recommendations:
        unique[(r["source_id"], r["destination_kind"], r["destination_id"], r["cargo_id"])] = r
    recommendations = list(unique.values())
    recommendations.sort(key=lambda x: (-x["priority"], -x["quantity"], x["source"], x["destination"]))
    sell = list({item["vehicle_id"]: item for item in sell}.values())
    return {"recommendations": recommendations, "in_progress": in_progress, "empty_departures": empty_departures, "excluded": excluded, "sell": sell,
            "summary": {"routes": len(recommendations), "in_progress": len(in_progress), "empty_departures": len(empty_departures), "excluded": len(excluded), "sell": len(sell), "sources": len(sources)},
            "snapshots": {"industry": industry_sid, "town": town_sid, "vehicles": vehicle_sid},
            }

def api_vehicle_needs(q: dict) -> dict:
    """Tram, bus and conservative ship fleet advice from the latest game snapshots."""
    gid = _gid()
    vehicle_sid = one("SELECT MAX(x.snapshot_id) sid FROM vehicle_state x JOIN snapshot s USING(snapshot_id) WHERE s.game_id=?", (gid,))
    station_sid = one("SELECT MAX(x.snapshot_id) sid FROM station_state x JOIN snapshot s USING(snapshot_id) WHERE s.game_id=?", (gid,))
    if not vehicle_sid or vehicle_sid["sid"] is None:
        return {"lines": [], "summary": {"buy": 0, "sell": 0, "expand": 0, "expand_vehicles": 0, "buy_vehicles": 0, "sell_vehicles": 0, "ok": 0}, "empty": True}
    vsid = vehicle_sid["sid"]
    ssid = station_sid["sid"] if station_sid and station_sid["sid"] is not None else -1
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
                                v.capacity, vs.load, vs.state, vs.speed_ms
                         FROM vehicle v JOIN vehicle_state vs ON vs.vehicle_id=v.vehicle_id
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
                            SUM(COALESCE(capacity, line_largest_capacity, 0)) AS total_capacity
                     FROM fleet_caps
                     GROUP BY line_id, vehicle_type""", (gid, vsid))
    # A save may use ships only; do not return early just because there are no bus/tram rows.
    fleet_by_line = {(r["line_id"], r["vehicle_type"]): r for r in fleet}

    # Passenger cargo has the language-neutral key "passengers".
    passenger_ids = {r["cargo_id"] for r in rows(
        "SELECT cargo_id FROM cargo_type WHERE game_id=? AND lower(COALESCE(key,''))='passengers'", (gid,))}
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
        demand_stop = (line_stops[0] if line_stops else {}) if vehicle_type == "BUS" else max(
            line_stops, key=lambda x: x["waiting_pax"], default={})
        waiting = int(demand_stop.get("waiting_pax") or 0)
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
            reserve_empty = math.ceil(waiting / largest_capacity) if largest_capacity and largest_capacity > 0 else 1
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
            if sell_vehicles:
                recommendation = "sell"
            elif largest_capacity is not None and waiting > largest_capacity and empty_count == 0:
                recommendation = "buy"
                buy_count = 1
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

            # Buy only the capacity deficit, rounded up to whole buses of the largest current size.
            if capacity > 0 and waiting > total_capacity:
                buy_count = math.ceil((waiting - total_capacity) / capacity)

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
                # Every bus is counted at the line's largest bus capacity.
                candidate_capacity = capacity
                if remaining_count - 1 < required_count:
                    break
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
            "capacity": largest_capacity, "total_capacity": v.get("total_capacity"), "recommendation": recommendation,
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

    # Passenger trains are expanded by adding one carriage to each full train.
    # Waiting passengers are intentionally ignored; only the train's own load factor matters.
    train_rows = rows("""SELECT vs.line_id, v.vehicle_id, v.name, v.model, v.capacity, v.parts,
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
    passenger_train_count_by_line: dict[int, int] = {}
    for train in train_rows:
        if train["line_id"] in passenger_line_ids:
            passenger_train_count_by_line[train["line_id"]] = passenger_train_count_by_line.get(train["line_id"], 0) + 1
        try:
            caps = json.loads(train.get("capacities") or "{}")
        except (TypeError, ValueError, json.JSONDecodeError):
            caps = {}
        if not isinstance(caps, dict):
            caps = {}
        passenger_capacity = sum(int(caps.get(str(cid), 0) or 0) for cid in passenger_ids)
        # Some exports omit the per-cargo map. Use total vehicle capacity only
        # when the latest line-capacity snapshot identifies this as a passenger line.
        if passenger_capacity <= 0 and train["line_id"] in passenger_line_ids:
            passenger_capacity = int(train.get("capacity") or 0)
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
        recommendation = "expand" if full_trains else "shrink" if shrink_trains else "ok"
        summary["expand"] = summary.get("expand", 0) + int(bool(full_trains))
        summary["expand_vehicles"] = summary.get("expand_vehicles", 0) + len(full_trains)
        summary["shrink"] = summary.get("shrink", 0) + int(bool(shrink_trains))
        summary["shrink_carriages"] = summary.get("shrink_carriages", 0) + shrink_carriages
        summary["ok"] += int(not full_trains and not shrink_trains)
        result.append({
            "line_id": line_id, "line_name": names.get(line_id) or f"#{line_id}",
            "town_name": None, "vehicle_type": "TRAIN", "vehicle_count": len(trains),
            "tram_count": len(trains), "empty_moving": 0, "in_depot": 0,
            "sell_vehicles": [], "expand_vehicles": full_trains, "shrink_vehicles": shrink_trains,
            "shrink_carriages": shrink_carriages, "buy_count": 0,
            "stop_name": None, "waiting": 0, "capacity": peak_capacity or None,
            "load": peak_load, "load_ratio": peak_ratio, "line_capacity": line_capacity, "train_capacity": trains_capacity,
            "suggested_vehicle": next((x.get("model") for x in trains if x.get("model")), None),
            "recommendation": recommendation, "recommendation_reason":
                ("Add one carriage to each full train: " + ", ".join(full_trains))
                if full_trains else
                (f"Remove {shrink_carriages} carriages in total; retain capacity above the current passenger load. "
                 + ", ".join(f'{x["name"]}: remove {x["remove"]}' for x in shrink_trains))
                if shrink_trains else
                ("Carriage reduction is checked only when every train is moving and carrying passengers."
                 if not all_trains_loaded_and_moving else
                 "No passenger train on this line is at 100% occupancy or has at least two removable spare carriages."),
        })


    # A paired passenger service has two trains on the same line, one for each direction.
    # Only recommend shortening when every train in that pair can lose a carriage.
    for train_line in (x for x in result if x.get("vehicle_type") == "TRAIN"):
        shrink_trains = train_line.get("shrink_vehicles") or []
        if shrink_trains and len(shrink_trains) != int(train_line.get("vehicle_count") or 0):
            train_line["shrink_vehicles"] = []
            train_line["shrink_carriages"] = 0
            train_line["recommendation"] = "ok"
            train_line["recommendation_reason"] = (
                "Carriage reduction is shown only when both trains in this passenger pair can remove carriages."
            )

    # Recalculate shrink counters after applying the paired-train rule.
    summary["shrink"] = 0
    summary["shrink_carriages"] = 0
    for train_line in (x for x in result if x.get("vehicle_type") == "TRAIN"):
        summary["shrink"] += int(bool(train_line.get("shrink_vehicles")))
        summary["shrink_carriages"] += int(train_line.get("shrink_carriages") or 0)

    # Ships are always included. Cargo-line advice is based on the industry's own output
    # stock and production/shipping figures, not thrown_away_cargo (which describes failed unloading).
    ship_rows = rows("""SELECT vs.line_id, v.vehicle_id, v.name, v.model, v.model_key, v.capacity,
                               vs.state, vs.speed_ms, vs.load
                        FROM vehicle v JOIN vehicle_state vs ON vs.vehicle_id=v.vehicle_id
                        WHERE v.game_id=? AND vs.snapshot_id=? AND vs.line_id IS NOT NULL
                          AND (v.carrier='WATER' OR v.icon_type='Ship')""", (gid, vsid))
    ship_by_line: dict[int, list] = {}
    for ship in ship_rows:
        ship_by_line.setdefault(ship["line_id"], []).append(ship)

    if ship_by_line:
        line_cargo: dict[int, set[int]] = {}
        for cap in rows("""SELECT lc.line_id, lc.cargo_id FROM line_capacity lc
                           JOIN snapshot sx USING(snapshot_id)
                           WHERE sx.game_id=? AND lc.snapshot_id=(
                               SELECT MAX(x.snapshot_id) FROM line_capacity x
                               JOIN snapshot sy USING(snapshot_id)
                               WHERE sy.game_id=sx.game_id AND x.line_id=lc.line_id)""", (gid,)):
            line_cargo.setdefault(cap["line_id"], set()).add(cap["cargo_id"])
        cargo_keys = {r["cargo_id"]: r["key"] for r in rows(
            "SELECT cargo_id, key FROM cargo_type WHERE game_id=?", (gid,))}

        # Read current output piles from both industries and warehouses. Warehouse stock
        # has already been resolved to real cargo IDs by the mod's stock_probe export.
        current_industry_rows = rows("""SELECT i.industry_id, i.name, i.stock_list, i.is_warehouse,
                                              ic.cargo_id, ic.produced_year, ic.shipped_year, ic.stock, ic.capacity
                                       FROM industry_cargo ic
                                       JOIN industry i ON i.game_id=? AND i.industry_id=ic.industry_id
                                       WHERE ic.snapshot_id=? AND ic.direction='out' AND i.gone IS NULL""",
                                    (gid, industry_sid))
        industry_current: dict[tuple[int, int], dict] = {}
        industry_by_stock_list: dict[int, list[tuple[int, int]]] = {}
        industry_by_name: dict[str, list[tuple[int, int]]] = {}
        for item in current_industry_rows:
            key = (int(item["industry_id"]), int(item["cargo_id"]))
            industry_current[key] = item
            stock_list = item.get("stock_list")
            if stock_list is not None:
                industry_by_stock_list.setdefault(int(stock_list), []).append(key)
            name_key = (item.get("name") or "").strip().casefold()
            if name_key:
                industry_by_name.setdefault(name_key, []).append(key)

        # A station group's catchment is the authoritative source set. Keep warehouse
        # entries: several warehouses can be reached from one station, while another
        # same-named warehouse with its own station remains outside this set.
        catch_by_group: dict[int, set[int]] = {}
        for station in rows("SELECT station_group, catch FROM station WHERE game_id=? AND gone IS NULL AND station_group IS NOT NULL", (gid,)):
            try:
                catch = json.loads(station.get("catch") or "[]")
            except (TypeError, ValueError, json.JSONDecodeError):
                continue
            if not isinstance(catch, list):
                continue
            group = int(station["station_group"])
            for entry in catch:
                if not isinstance(entry, dict):
                    continue
                stock_list = entry.get("stock_list")
                if stock_list is not None:
                    catch_by_group.setdefault(group, set()).add(int(stock_list))

        # Cache the all-time high of the *combined* stock for a station/cargo pair.
        # The tuple of source IDs keeps independent station catchments separate.
        max_stock_by_key: dict[tuple[tuple[int, ...], int], int] = {}
        ship_line_names = {r["line_id"]: r["name"] for r in rows(
            "SELECT line_id, name FROM line WHERE game_id=? AND gone IS NULL", (gid,))}

        for line_id, ships in ship_by_line.items():
            carried = line_cargo.get(line_id, set())
            has_passengers = any(cargo_keys.get(cid) == "passengers" for cid in carried)
            has_freight = any(cargo_keys.get(cid) != "passengers" for cid in carried)
            mixed = has_passengers and has_freight

            # For each cargo, use all caught warehouses when present; otherwise use
            # the caught industry's output. This avoids counting an industry's source
            # pile twice when its goods have been transferred into a warehouse.
            matched_by_cargo: dict[int, set[int]] = {}
            if has_freight:
                for stop in stop_by_line.get(line_id, []):
                    stock_lists = catch_by_group.get(stop.get("station_group"), set())
                    stop_matches: list[tuple[int, int]] = []
                    for stock_list in stock_lists:
                        stop_matches.extend(industry_by_stock_list.get(stock_list, []))
                    if not stop_matches:
                        stop_key = (stop.get("stop_name") or "").strip().casefold()
                        stop_matches = industry_by_name.get(stop_key, [])
                    by_cargo: dict[int, list[tuple[int, int]]] = {}
                    for key in stop_matches:
                        if key[1] in carried:
                            by_cargo.setdefault(key[1], []).append(key)
                    for cargo_id, keys in by_cargo.items():
                        warehouse_keys = [key for key in keys if industry_current[key].get("is_warehouse")]
                        selected = warehouse_keys or [key for key in keys if not industry_current[key].get("is_warehouse")]
                        bucket = matched_by_cargo.setdefault(cargo_id, set())
                        bucket.update(key[0] for key in selected)

            measurements = []
            for cargo_id, ids_set in matched_by_cargo.items():
                source_ids = tuple(sorted(ids_set))
                items = [industry_current[(iid, cargo_id)] for iid in source_ids if (iid, cargo_id) in industry_current]
                if not items:
                    continue
                stock = sum(int(item.get("stock") or 0) for item in items)
                stock_capacity = sum(int(item.get("capacity") or 0) for item in items)
                source_names = list(dict.fromkeys(item.get("name") or f"#{item['industry_id']}" for item in items))
                source_name = " + ".join(source_names)
                cache_key = (source_ids, cargo_id)
                if cache_key not in max_stock_by_key:
                    global_cache_key = (gid, source_ids, cargo_id)
                    with _ship_stock_max_lock:
                        cached = _ship_stock_max_cache.get(global_cache_key)
                        placeholders = ",".join("?" for _ in source_ids)
                        if cached is None:
                            max_row = one(f"""SELECT MAX(total_stock) AS max_stock FROM (
                                                 SELECT ic.snapshot_id, SUM(ic.stock) AS total_stock
                                                 FROM industry_cargo ic
                                                 JOIN snapshot s ON s.snapshot_id=ic.snapshot_id
                                                 WHERE s.game_id=? AND ic.snapshot_id<=?
                                                   AND ic.industry_id IN ({placeholders})
                                                   AND ic.cargo_id=? AND ic.direction='out'
                                                 GROUP BY ic.snapshot_id)""",
                                          (gid, industry_sid, *source_ids, cargo_id)) or {}
                            max_stock = int(max_row["max_stock"] or 0)
                        else:
                            max_stock, last_snapshot_id = cached
                            if industry_sid > last_snapshot_id:
                                max_row = one(f"""SELECT MAX(total_stock) AS max_stock FROM (
                                                     SELECT ic.snapshot_id, SUM(ic.stock) AS total_stock
                                                     FROM industry_cargo ic
                                                     JOIN snapshot s ON s.snapshot_id=ic.snapshot_id
                                                     WHERE s.game_id=? AND ic.snapshot_id>? AND ic.snapshot_id<=?
                                                       AND ic.industry_id IN ({placeholders})
                                                       AND ic.cargo_id=? AND ic.direction='out'
                                                     GROUP BY ic.snapshot_id)""",
                                              (gid, last_snapshot_id, industry_sid, *source_ids, cargo_id)) or {}
                                max_stock = max(max_stock, int(max_row["max_stock"] or 0))
                        max_stock = max(max_stock, stock)
                        _ship_stock_max_cache[global_cache_key] = (
                            max_stock, max(industry_sid, cached[1]) if cached else industry_sid)
                    max_stock_by_key[cache_key] = max_stock
                max_stock = max_stock_by_key[cache_key]
                produced_year = sum(float(item.get("produced_year") or 0) for item in items)
                shipped_year = sum(float(item.get("shipped_year") or 0) for item in items)
                stock_pct = stock / stock_capacity if stock_capacity > 0 else 0
                measurements.append({
                    "industry_id": source_ids[0], "source_ids": source_ids, "cargo_id": cargo_id,
                    "industry_name": source_name, "stock": stock, "stock_capacity": stock_capacity,
                    "max_stock": max_stock, "stock_pct": stock_pct,
                    "produced_year": produced_year, "shipped_year": shipped_year,
                    "pressure_active": max_stock > 0 and stock >= max_stock,
                })
            pressure = max(measurements, key=lambda x: (x["stock_pct"], x["produced_year"] - x["shipped_year"])) if measurements else None

            # Match the bus logic: a previous load > 0 on this same line proves that
            # the vehicle has already transported cargo. An empty ship without that
            # history is the single "new/unproven" ship we allow on the line.
            unproven_empty_ships = rows("""SELECT v.vehicle_id, v.name
                                           FROM vehicle v
                                           JOIN vehicle_state vs ON vs.vehicle_id=v.vehicle_id
                                           WHERE v.game_id=? AND vs.snapshot_id=? AND vs.line_id=?
                                             AND (v.carrier='WATER' OR v.icon_type='Ship')
                                             AND COALESCE(vs.load,0)=0
                                             AND NOT EXISTS (
                                                 SELECT 1
                                                 FROM vehicle_state old
                                                 JOIN snapshot os ON os.snapshot_id=old.snapshot_id
                                                 WHERE os.game_id=v.game_id
                                                   AND old.vehicle_id=v.vehicle_id
                                                   AND old.line_id=vs.line_id
                                                   AND COALESCE(old.load,0)>0
                                             )
                                           ORDER BY v.name, v.vehicle_id""", (gid, vsid, line_id))
            # Latch the purchase request once the industry reaches its all-time
            # stock record. A temporary dip (for example 300 -> 299) must not
            # make the recommendation disappear. Clear it only after an empty
            # ship with no previous cargo-load evidence is present on this line.
            if pressure:
                pending_key = (gid, line_id, pressure["source_ids"], pressure["cargo_id"])
                with _ship_stock_max_lock:
                    if unproven_empty_ships:
                        _ship_purchase_pending.discard(pending_key)
                    elif pressure["pressure_active"]:
                        _ship_purchase_pending.add(pending_key)
                    pressure["purchase_pending"] = pending_key in _ship_purchase_pending
            else:
                pressure = None

            models: dict[str, list] = {}
            for ship in ships:
                model_key = ship.get("model_key") or ship.get("model") or "unknown"
                models.setdefault(model_key, []).append(ship)
            preferred_key, preferred_ships = max(models.items(), key=lambda item: len(item[1]))
            preferred_model = preferred_ships[0].get("model") or preferred_key
            largest_capacity = max((int(x.get("capacity") or 0) for x in ships), default=0)

            recommendation = "ok"
            buy_count = 0
            reason = "passenger" if not has_freight else "unmatched"
            reason_text = ""

            if mixed:
                recommendation = "review"
                reason = "mixed"
                reason_text = "Passenger and cargo traffic share this line."
            elif has_freight and pressure:
                if pressure.get("purchase_pending") and not unproven_empty_ships:
                    recommendation = "buy"
                    buy_count = 1
                    reason = "stock_record_high"
                    reason_text = (
                        f'{pressure["industry_name"]}: stock {pressure["stock"]}/'
                        f'{pressure["stock_capacity"]} reached the all-time high '
                        f'({pressure["max_stock"]}). Add one ship.'
                    )
                elif pressure.get("purchase_pending"):
                    reason = "new_ship_already_assigned"
                    reason_text = (
                        f'{pressure["industry_name"]}: stock is at its all-time high, '
                        'but one empty ship has not transported cargo yet.'
                    )
                else:
                    reason = "below_record_high"
                    reason_text = (
                        f'{pressure["industry_name"]}: stock {pressure["stock"]} is below '
                        f'the all-time high of {pressure["max_stock"]}.'
                    )
            elif has_freight:
                reason = "unmatched"
                reason_text = "Could not match this cargo line to current output stock in its station catchment."

            summary["buy"] += int(buy_count > 0)
            summary["buy_vehicles"] += buy_count
            summary["ok"] += int(buy_count == 0)
            result.append({
                "line_id": line_id, "line_name": ship_line_names.get(line_id) or f"#{line_id}",
                "town_name": pressure.get("industry_name") if pressure else None, "vehicle_type": "SHIP",
                "vehicle_count": len(ships), "tram_count": len(ships),
                "empty_moving": sum(1 for x in ships if x.get("state") == "EN_ROUTE"
                                    and (x.get("speed_ms") or 0) > 0 and (x.get("load") or 0) == 0),
                "in_depot": sum(1 for x in ships if x.get("state") == "IN_DEPOT"),
                "sell_vehicles": [], "buy_count": buy_count,
                "stop_name": pressure.get("industry_name") if pressure else
                             "mixed passenger/cargo" if mixed else "industry not matched" if has_freight else "passenger line",
                "waiting": 0, "capacity": largest_capacity, "total_capacity": None,
                "stock": pressure.get("stock") if pressure else None,
                "stock_capacity": pressure.get("stock_capacity") if pressure else None,
                "max_stock": pressure.get("max_stock") if pressure else None,
                "unproven_empty_ships": len(unproven_empty_ships) if has_freight else 0,
                "stock_pct": pressure.get("stock_pct") if pressure else None,
                "produced_year": pressure.get("produced_year") if pressure else None,
                "shipped_year": pressure.get("shipped_year") if pressure else None,
                "stock_delta": None,
                "stock_history_days": None,
                "recommendation": recommendation, "suggested_vehicle": preferred_model,
                "reason": reason, "recommendation_reason": reason_text,
            })
    result.sort(key=lambda x: ({"buy_sell": 0, "buy": 0, "review": 0, "expand": 0, "sell": 1, "shrink": 1, "ok": 2}[x["recommendation"]],
                               (x["town_name"] or "").casefold(), x["line_name"].casefold()))
    return {"lines": result, "summary": summary, "empty": False}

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
    "/api/overview": api_overview, "/api/freight_advisor": api_freight_advisor, "/api/vehicle_needs": api_vehicle_needs, "/api/cost": api_cost, "/api/finance": api_finance, "/api/journal": api_journal, "/api/alerts": api_alerts, "/api/lines": api_lines,
    "/api/line_history": api_line_history, "/api/vehicles": api_vehicles, "/api/fleet": api_fleet, "/api/vehicle_history": api_vehicle_history, "/api/towns": api_towns,
    "/api/town_history": api_town_history, "/api/industries": api_industries, "/api/industry_history": api_industry_history, "/api/stations": api_stations,
    "/api/station_history": api_station_history, "/api/depots": api_depots, "/api/map": api_map, "/api/map_cargo": api_map_cargo, "/api/geo": api_geo, "/api/heightmap": api_heightmap, "/api/line_paths": api_line_paths, "/api/distance": api_distance, "/api/travellings": api_travellings, "/api/diag": api_diag, "/api/views": api_views,
    "/api/games": api_games, "/api/music": api_music, "/api/models": api_models, "/api/line_finance": api_line_finance,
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
        if u.path not in ("/api/cmd", "/api/activity", "/api/views", "/api/travellings", "/api/keyframes", "/api/backup", "/api/restore", "/api/select_game", "/api/forget_game"):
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
            res = write_command(str(body.get("cmd", "")), body.get("args") or {})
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
    try:
        srv.serve_forever()
    except KeyboardInterrupt:
        pass
    return 0


if __name__ == "__main__":
    sys.exit(main())
