# Telemetry analysis — weekly refresh

Everything here is local: a raw-signal export from TelemetryDeck, a DuckDB
file, and a report script. Nothing needs an API key.

```
tools/telemetry/
  export_playground.js   paste into the TelemetryDeck Playground (Chrome DevTools)
  load.py                decode an export into data/telemetry.duckdb
  report.py              the beta report (markdown)
  exclude_users.txt      user ids treated as "not a tester" (you)
  data/export_*.enc.txt  the exports (full dump from 2026-08-01 each time)
  data/telemetry.duckdb  one row per signal; rebuilt on every load
  reports/report_*.md    saved reports
```

## Refresh (≈5 minutes)

1. Chrome → <https://dashboard.telemetrydeck.com> → shoulda said same →
   **Explore → Playground → JSON Editor**. Keep the tab in the foreground.
2. DevTools console → paste all of `export_playground.js` → Enter.
   `tdExport.status()` shows progress; "done" puts an orange **COPY EXPORT**
   button top-left. Click it.
3. Terminal, from the repo root:

```bash
pbpaste > tools/telemetry/data/export_$(date +%F).enc.txt && python3 tools/telemetry/load.py && python3 tools/telemetry/report.py > tools/telemetry/reports/report_$(date +%F).md
```

Requirements: `pip3 install duckdb pandas tabulate` (already installed here).

## Why the export goes through the Playground

TelemetryDeck's query API and personal access tokens are paid-plan only. The
dashboard's Playground runs the same `scan` query (raw rows, `limit`/`offset`
paging) on the free plan. The script drives the JSON editor, reads the
responses the page itself fetches, and hands you the rows via the clipboard —
the login token is never touched. Two Playground quirks the script works
around: identical queries are served from cache (so every query gets a unique
end-millisecond) and the result table stalls the tab (so it is hidden).

## Facts about the data you must not forget

- **`count`.** TelemetryDeck rolls identical signals within an hour into one
  row with `count > 1`. Always `SUM(count)`; `report.py` does.
- **Hour-floored timestamps.** `ts` is the top of the hour, UTC. Order events
  inside a run by `deal_number`, not time.
- **Channels.** `test_mode = true` is every Xcode (DEBUG) build — your own
  play. `is_testflight = 'true'` is the beta. `report.py` uses the beta and
  subtracts `exclude_users.txt`; `--channel debug` / `--all` flip that.
- **Per-install ids.** Reinstalling (or a vendor-id reset) mints a new user
  id — the same phone can show up more than once.
- **Pre-v7.15 gaps** (see TELEMETRY.md): no `deal_end won=0` on the fatal
  deal (read the last `deal_start` of a lost run instead), resumed climbs
  carry `run_id = NULL`, tutorial step 0 unlogged.

## Ad-hoc queries

```python
import duckdb
con = duckdb.connect('tools/telemetry/data/telemetry.duckdb', read_only=True)
con.sql("SELECT type, sum(count) FROM events WHERE is_testflight='true' GROUP BY 1 ORDER BY 2 DESC").show()
con.sql("SELECT p['item_id'], sum(count) FROM events WHERE type='item_bought' GROUP BY 1").show()
```

Custom params live in the `p` map (`p['outcome']`, `p['stage_reached']`…);
the envelope (`run_id`, `game_mode`, `deck`, `tier`, `seed`, `deal_number`,
`build`) is lifted into real columns.
