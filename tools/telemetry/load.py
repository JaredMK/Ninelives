#!/usr/bin/env python3
"""Load a TelemetryDeck Playground export (td-scan-enc-v1) into DuckDB.

    python3 tools/telemetry/load.py [export.enc.txt ...] [--db tools/telemetry/data/telemetry.duckdb]

Defaults to the newest `tools/telemetry/data/export_*.enc.txt`. Every export
is a full dump from the epoch, and the `events` table is rebuilt from scratch on
every run, so refreshing is "export again (see export_playground.js), then run
this again". One row per TelemetryDeck signal row; `count` carries Druid's
hourly roll-up (identical signals inside one hour are stored once with count>1
— always SUM(count), never COUNT(*), when you want event counts).

Columns:
  ts            hour-floored UTC timestamp (TelemetryDeck floors to the hour)
  user_id       TelemetryDeck's salted per-install id (64 hex)
  session_id    SDK session UUID
  type          event name (session_start, run_end, item_fired, …)
  count         roll-up multiplicity
  test_mode     TelemetryDeck isTestMode (true = DEBUG/Xcode builds)
  app_version   "1.0 (build 3)"      is_testflight/is_debug/is_simulator  "true"/"false"
  device, os_version, distinct_days
  build         BuildStamp version from the app ("v7.06") — the real build filter
  run_id, game_mode, deck, tier, seed, deal_number   the envelope (NULL in menus)
  p             MAP of every other custom param (p['outcome'], p['item_id'], …)
"""
import sys, json, os, glob
import duckdb

HERE = os.path.dirname(os.path.abspath(__file__))
DATA = os.path.join(HERE, "data")
ENVELOPE = ("build", "run_id", "game_mode", "deck", "tier", "seed", "deal_number")

def decode(path):
    with open(path) as f:
        hdr = json.loads(f.readline())
        assert hdr.get("format") == "td-scan-enc-v1", f"{path}: unknown format"
        d, users, sess, runs = hdr["dict"], hdr["users"], hdr["sess"], hdr["runs"]
        from datetime import datetime, timezone
        epoch_ms = int(datetime.fromisoformat(hdr["epoch"].replace("Z", "+00:00"))
                       .astimezone(timezone.utc).timestamp() * 1000)
        for line in f:
            line = line.strip()
            if not line:
                continue
            t, u, s, ty, cnt, tm, ver, tf, dbg, sim, model, osv, days, pl = json.loads(line)
            p = {}
            for i in range(0, len(pl), 2):
                k, v = d[pl[i]], d[pl[i + 1]]
                if k == "run_id" and v.startswith("r") and v[1:].isdigit():
                    v = runs[int(v[1:])]
                p[k] = v
            env = {k: p.pop(k, None) for k in ENVELOPE}
            if env["run_id"] == "none":
                env["run_id"] = None
            dn = env["deal_number"]
            yield (
                epoch_ms + t * 3_600_000, users[u], sess[s], d[ty], int(cnt), bool(tm),
                d[ver] or None, d[tf] or None, d[dbg] or None, d[sim] or None,
                d[model] or None, d[osv] or None, d[days] or None,
                env["build"], env["run_id"], env["game_mode"], env["deck"], env["tier"], env["seed"],
                int(dn) if dn and dn.lstrip("-").isdigit() else None, p,
            )

def main(argv):
    db = os.path.join(DATA, "telemetry.duckdb")
    files = []
    it = iter(argv)
    for a in it:
        if a == "--db":
            db = next(it)
        else:
            files.append(a)
    if not files:
        files = sorted(glob.glob(os.path.join(DATA, "export_*.enc.txt")))[-1:]
    if not files:
        sys.exit("no export files found — run export_playground.js first")
    if len(files) > 1:
        sys.exit("load exactly one export: every export is a full dump from the epoch, "
                 "and Druid legitimately stores identical rows more than once, so files "
                 "cannot be merged safely. Newest is used when none is given.")

    path = files[0]
    rows = list(decode(path))
    print(f"{os.path.basename(path)}: {len(rows)} rows")

    con = duckdb.connect(db)
    con.execute("DROP TABLE IF EXISTS events")
    con.execute("""
        CREATE TABLE events (
            ts TIMESTAMP, user_id VARCHAR, session_id VARCHAR, type VARCHAR, count INTEGER,
            test_mode BOOLEAN, app_version VARCHAR, is_testflight VARCHAR, is_debug VARCHAR,
            is_simulator VARCHAR, device VARCHAR, os_version VARCHAR, distinct_days VARCHAR,
            build VARCHAR, run_id VARCHAR, game_mode VARCHAR, deck VARCHAR, tier VARCHAR,
            seed VARCHAR, deal_number INTEGER, p MAP(VARCHAR, VARCHAR)
        )
    """)
    con.executemany(
        "INSERT INTO events VALUES (to_timestamp(?/1000.0), ?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)",
        rows)
    con.execute("CREATE INDEX ev_run ON events(run_id)")
    con.execute("CREATE INDEX ev_user ON events(user_id)")
    n, s = con.execute("SELECT sum(count), count(*) FROM events").fetchone()
    lo, hi = con.execute("SELECT min(ts), max(ts) FROM events").fetchone()
    print(f"{db}: {s} rows / {n} signals, {lo} → {hi}")
    con.close()

if __name__ == "__main__":
    main(sys.argv[1:])
