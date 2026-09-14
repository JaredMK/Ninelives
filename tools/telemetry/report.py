#!/usr/bin/env python3
"""Beta analysis over tools/telemetry/data/telemetry.duckdb.

    python3 tools/telemetry/report.py            # markdown to stdout
    python3 tools/telemetry/report.py --all      # don't exclude anyone (compare)
    python3 tools/telemetry/report.py --channel debug   # look at Xcode play instead

The BETA population = signals with is_testflight='true', minus every id in
exclude_users.txt. Every count is SUM(count) (Druid hourly roll-up), never a
row count. Timestamps are hour-floored by TelemetryDeck, so "same day" is UTC.
"""
import sys, os, duckdb
from statistics import median

HERE = os.path.dirname(os.path.abspath(__file__))
DB = os.path.join(HERE, "data", "telemetry.duckdb")

def excluded():
    ids = []
    with open(os.path.join(HERE, "exclude_users.txt")) as f:
        for line in f:
            line = line.strip()
            if line and not line.startswith("#"):
                ids.append(line)
    return ids

def main(argv):
    con = duckdb.connect(DB, read_only=True)
    channel = "testflight"
    excl = excluded()
    it = iter(argv)
    for a in it:
        if a == "--all": excl = []
        if a == "--channel": channel = next(it)
    chan = {"testflight": "is_testflight='true'",
            "debug": "test_mode",
            "release": "is_testflight='false' AND NOT test_mode",
            "any": "true"}[channel]
    not_in = ("AND user_id NOT IN (" + ",".join("'%s'" % e for e in excl) + ")") if excl else ""
    con.execute(f"CREATE TEMP VIEW beta AS SELECT *, substr(user_id,1,8) AS uid FROM events WHERE {chan} {not_in}")

    out = []
    def h(t): out.append(f"\n## {t}\n")
    def p(t=""): out.append(t)
    def table(sql, note=None):
        df = con.sql(sql).to_df()
        if df.empty:
            out.append("_(no rows)_")
        else:
            out.append(df.to_markdown(index=False, floatfmt=".2f"))
        if note: out.append(f"\n{note}")
        out.append("")
        return df

    lo, hi = con.execute("SELECT min(ts), max(ts) FROM beta").fetchone()
    nsig = con.execute("SELECT sum(count) FROM beta").fetchone()[0]
    nusers = con.execute("SELECT count(DISTINCT user_id) FROM beta").fetchone()[0]
    p(f"# Shoulda Said Same — beta telemetry report\n")
    p(f"Population: channel `{channel}`, {nusers} installs, {nsig} signals, {lo} → {hi} (UTC). "
      f"Excluded ids: {len(excl)} ({', '.join(e[:8] for e in excl) or 'none'}).")
    p("Ids are the first 8 hex of TelemetryDeck's per-install user id.")

    # ---------------------------------------------------------------- 3 census
    h("3. Install census (every channel) — who is who")
    table("""
      SELECT substr(user_id,1,8) AS uid,
        CASE WHEN bool_or(test_mode) THEN 'debug (Xcode)' WHEN bool_or(is_testflight='true') THEN 'TestFlight' ELSE 'release build' END AS channel,
        string_agg(DISTINCT device, '/') AS device, string_agg(DISTINCT os_version, '/') AS os,
        string_agg(DISTINCT build, ' ') AS builds,
        count(DISTINCT session_id) AS sdk_sessions, count(DISTINCT ts::date) AS days_active,
        sum(count) AS signals,
        sum(CASE WHEN type='run_start' THEN count ELSE 0 END) AS runs,
        min(ts) AS first_seen, max(ts) AS last_seen,
        CASE WHEN user_id IN ({ids}) THEN 'EXCLUDED' ELSE '' END AS flag
      FROM events GROUP BY user_id ORDER BY signals DESC""".format(ids=",".join("'%s'" % e for e in excl) or "''"),
      "Every install TelemetryDeck has seen. `debug (Xcode)` rows are DEBUG builds (TelemetryDeck's test mode) — "
      "the developer's own play by construction. The excluded TestFlight id shares the debug rows' exact "
      "device + OS and is the heaviest TestFlight player by a wide margin.")

    # ---------------------------------------------------------------- 4 retention
    h("4. Retention")
    table("""
      SELECT uid, string_agg(DISTINCT device, '/') AS device, string_agg(DISTINCT build, ' ') AS builds,
        sum(CASE WHEN type='session_start' THEN count ELSE 0 END) AS session_starts,
        count(DISTINCT session_id) AS sdk_sessions,
        count(DISTINCT ts::date) AS days_active,
        min(ts)::date AS first_day, max(ts)::date AS last_day,
        date_diff('day', min(ts), max(ts)) AS span_days,
        round(date_diff('hour', min(ts), max(ts))/24.0, 1) AS span_days_frac,
        sum(count) AS signals
      FROM beta GROUP BY uid ORDER BY signals DESC""",
      "`session_starts` = the app's own session_start (launch + every foreground return). "
      "`sdk_sessions` = TelemetryDeck's session id (a new one per cold launch / long background). "
      "`days_active` = distinct UTC calendar days with any signal.")
    table("""
      SELECT count(*) AS testers,
        sum(CASE WHEN ndays>1 THEN 1 ELSE 0 END) AS played_more_than_one_day,
        sum(CASE WHEN ndays>2 THEN 1 ELSE 0 END) AS played_3plus_days,
        sum(CASE WHEN span>=2 THEN 1 ELSE 0 END) AS came_back_after_2plus_days
      FROM (SELECT uid, count(DISTINCT ts::date) AS ndays, date_diff('day', min(ts), max(ts)) span FROM beta GROUP BY uid)""")
    table("""
      SELECT ts::date AS day, count(DISTINCT uid) AS active_testers, string_agg(DISTINCT uid, ' ') AS who
      FROM beta GROUP BY 1 ORDER BY 1""", "Daily active testers (UTC days).")

    # ---------------------------------------------------------------- 5 modes
    h("5. Mode split")
    table("""
      SELECT uid,
        sum(CASE WHEN type='mode_start' AND p['picked_mode']='zen' THEN count ELSE 0 END) AS zen_games,
        sum(CASE WHEN type='zen_end' THEN count ELSE 0 END) AS zen_finished,
        sum(CASE WHEN type='zen_end' AND p['outcome']='win' THEN count ELSE 0 END) AS zen_wins,
        sum(CASE WHEN type='run_start' AND game_mode='climb' THEN count ELSE 0 END) AS climbs,
        sum(CASE WHEN type='run_start' AND game_mode='endless' THEN count ELSE 0 END) AS endless,
        sum(CASE WHEN type='run_end' THEN count ELSE 0 END) AS run_ends
      FROM beta GROUP BY uid ORDER BY climbs DESC, zen_games DESC""")
    table("""
      SELECT deck, tier, count(*) AS climbs, count(DISTINCT uid) AS testers
      FROM beta WHERE type='run_start' AND game_mode='climb' GROUP BY 1,2 ORDER BY 3 DESC""",
      "Deck / tier picked per climb start.")
    table("""
      SELECT deck, p['zen_diff'] AS zen_diff, count(*) AS games, count(DISTINCT uid) AS testers
      FROM beta WHERE type='mode_start' AND p['picked_mode']='zen' GROUP BY 1,2 ORDER BY 3 DESC""",
      "Zen: deck / difficulty.")
    table("""
      SELECT p['zen_diff'] AS zen_diff, p['outcome'] AS outcome, count(*) AS games,
        round(median(p['seconds']::INT)) AS median_seconds
      FROM beta WHERE type='zen_end' GROUP BY 1,2 ORDER BY 1,2""", "Zen outcomes (only finished games emit zen_end).")

    # ---------------------------------------------------------------- 6 where runs end
    h("6. Where runs end")
    table("""
      SELECT game_mode, p['outcome'] AS outcome, count(*) AS runs, count(DISTINCT uid) AS testers,
        round(avg(p['stage_reached']::INT),2) AS avg_stage, round(avg(p['deals_played']::INT),1) AS avg_deals,
        round(median(p['seconds']::INT)/60.0,1) AS median_minutes, round(avg(p['score']::INT)) AS avg_score
      FROM beta WHERE type='run_end' GROUP BY 1,2 ORDER BY 1,2""")
    starts, ends = con.execute("""SELECT
        (SELECT count(*) FROM beta WHERE type='run_start'),
        (SELECT count(*) FROM beta WHERE type='run_end')""").fetchone()
    p(f"run_start = {starts}, run_end = {ends}: {starts-ends} run(s) started with no recorded end "
      f"(still live, wiped, or the app was killed before the flush).\n")
    table("""
      SELECT p['stage_reached']::INT AS stage_reached, p['outcome'] AS outcome, count(*) AS runs, count(DISTINCT uid) AS testers
      FROM beta WHERE type='run_end' AND game_mode='climb' GROUP BY 1,2 ORDER BY 1,2""", "Climb runs by stage reached.")
    table("""
      SELECT p['deals_played']::INT AS deals_played, count(*) AS runs
      FROM beta WHERE type='run_end' AND game_mode='climb' GROUP BY 1 ORDER BY 1""", "Climb runs by deals played.")
    table("""
      WITH lost AS (SELECT run_id FROM beta WHERE type='run_end' AND p['outcome']='loss'),
           last AS (SELECT run_id, max(deal_number) AS dn FROM beta WHERE type='deal_start' AND run_id IN (SELECT run_id FROM lost) GROUP BY 1)
      SELECT b.uid, p['stage']::INT AS stage, b.deal_number AS fatal_deal, p['cards']::INT AS cards, p['piles']::INT AS piles,
        p['rating'] AS rating, p['pillars'] AS pillars, p['bases'] AS bases, p['same_power'] AS same_power
      FROM beta b JOIN last l ON b.run_id=l.run_id AND b.deal_number=l.dn
      WHERE b.type='deal_start' ORDER BY stage, cards""",
      "THE FATAL DEAL, one row per lost run, read from the last `deal_start` of the run. "
      "(Builds before v7.15 never emitted the fatal deal's `deal_end`, so `deal_end won=0` is empty below and "
      "every deal-level win rate in this report is 100% by construction; v7.15 fixes that.)")
    table("""
      SELECT p['stage']::INT AS stage, p['cards']::INT AS cards, p['piles']::INT AS piles, p['rating'] AS rating,
        count(*) AS deaths, count(DISTINCT uid) AS testers, count(DISTINCT run_id) AS runs
      FROM beta WHERE type='deal_end' AND p['won']='0' GROUP BY 1,2,3,4 ORDER BY 5 DESC, 1""",
      "deal_end won=0 (populated from v7.15 on).")
    table("""
      SELECT uid, count(*) AS orphan_deal_starts, count(DISTINCT session_id) AS sessions, min(ts) AS first_seen, max(ts) AS last_seen,
        max(p['stage']::INT) AS max_stage
      FROM beta WHERE type='deal_start' AND run_id IS NULL GROUP BY 1 ORDER BY 2 DESC""",
      "RESUMED-RUN SEGMENTS with no run_id: a climb continued after a cold launch (builds before v7.15 lost the envelope). "
      "Their deaths never produced a run_end, so the loss count above is a floor.")
    table("""
      SELECT p['stage']::INT AS stage, count(*) AS deals,
        sum(CASE WHEN p['won']='1' THEN 1 ELSE 0 END) AS won,
        round(100.0*sum(CASE WHEN p['won']='1' THEN 1 ELSE 0 END)/count(*),1) AS win_pct
      FROM beta WHERE type='deal_end' GROUP BY 1 ORDER BY 1""", "Deal win rate by stage (all deals).")
    table("""
      SELECT p['piles']::INT AS piles, p['cards']::INT AS cards, count(*) AS deals,
        round(100.0*sum(CASE WHEN p['won']='1' THEN 1 ELSE 0 END)/count(*),1) AS win_pct
      FROM beta WHERE type='deal_end' GROUP BY 1,2 HAVING count(*)>=3 ORDER BY win_pct, deals DESC""",
      "Deal win rate by shape (≥3 deals).")
    table("""
      SELECT deck, tier, count(*) AS runs,
        sum(CASE WHEN p['outcome']='win' THEN 1 ELSE 0 END) AS wins,
        sum(CASE WHEN p['outcome']='loss' THEN 1 ELSE 0 END) AS losses,
        sum(CASE WHEN p['outcome']='abandon' THEN 1 ELSE 0 END) AS abandons,
        round(100.0*sum(CASE WHEN p['outcome']='win' THEN 1 ELSE 0 END)/count(*),1) AS win_pct
      FROM beta WHERE type='run_end' AND game_mode='climb' GROUP BY 1,2 ORDER BY 3 DESC""", "Climb win rate by deck/tier.")
    table("""
      SELECT uid, count(*) AS runs, sum(CASE WHEN p['outcome']='win' THEN 1 ELSE 0 END) AS wins,
        max(p['stage_reached']::INT) AS best_stage, round(avg(p['stage_reached']::INT),2) AS avg_stage
      FROM beta WHERE type='run_end' AND game_mode='climb' GROUP BY 1 ORDER BY runs DESC""", "Per tester.")

    # ---------------------------------------------------------------- 7 session length
    h("7. Session length")
    secs = [r[0] for r in con.execute("SELECT p['seconds']::INT FROM beta WHERE type='session_end'").fetchall()]
    if secs:
        s = sorted(secs)
        q = lambda f: s[min(len(s)-1, int(f*len(s)))]
        p(f"session_end count = {len(s)}; median = {median(s)/60:.1f} min; "
          f"p25 = {q(.25)/60:.1f}, p75 = {q(.75)/60:.1f}, p90 = {q(.9)/60:.1f}, max = {max(s)/60:.1f} min. "
          f"A 'session' here ends whenever the app is backgrounded, so a phone-lock splits one sitting into several.\n")
    table("""
      SELECT CASE WHEN s<60 THEN '< 1 min' WHEN s<300 THEN '1-5 min' WHEN s<900 THEN '5-15 min'
                  WHEN s<1800 THEN '15-30 min' WHEN s<3600 THEN '30-60 min' ELSE '60+ min' END AS bucket,
        count(*) AS sessions, round(sum(s)/3600.0,1) AS hours
      FROM (SELECT p['seconds']::INT s FROM beta WHERE type='session_end') GROUP BY 1
      ORDER BY min(s)""")
    table("""
      SELECT uid, count(*) AS sessions, round(sum(p['seconds']::INT)/60.0,1) AS total_minutes,
        round(median(p['seconds']::INT)/60.0,1) AS median_minutes, round(max(p['seconds']::INT)/60.0,1) AS longest_minutes
      FROM beta WHERE type='session_end' GROUP BY 1 ORDER BY total_minutes DESC""", "Total time played per tester (sum of session_end seconds).")

    # ---------------------------------------------------------------- 8 bases
    h("8. Base discovery")
    table("""
      WITH d AS (SELECT uid, run_id, deal_number, p['bases'] AS bases FROM beta WHERE type='deal_start')
      SELECT uid,
        (SELECT count(*) FROM d d2 WHERE d2.uid=x.uid) AS deals,
        (SELECT count(*) FROM d d2 WHERE d2.uid=x.uid AND bases <> '-,-,-') AS deals_with_base_equipped,
        sum(CASE WHEN type='base_equipped' THEN count ELSE 0 END) AS base_equipped,
        sum(CASE WHEN type='base_fired' THEN count ELSE 0 END) AS base_fired,
        sum(CASE WHEN type='base_expired_uncharged' THEN count ELSE 0 END) AS base_expired_uncharged,
        sum(CASE WHEN type='item_bought' AND p['item_id'] IN (SELECT DISTINCT p['base_id'] FROM beta WHERE type='base_equipped') THEN count ELSE 0 END) AS bases_bought
      FROM beta x GROUP BY uid ORDER BY base_equipped DESC""",
      "`base_expired_uncharged` fires per charged-but-unfired base at every deal end, so one ignored base across a 6-deal run counts 6. "
      "Anyone with base_equipped > 0 and base_fired = 0 has never tapped a base.")
    table("""
      SELECT p['base_id'] AS base_id, count(DISTINCT uid) AS testers,
        sum(CASE WHEN type='base_equipped' THEN count ELSE 0 END) AS equipped,
        sum(CASE WHEN type='base_fired' THEN count ELSE 0 END) AS fired,
        sum(CASE WHEN type='base_expired_uncharged' THEN count ELSE 0 END) AS expired_uncharged
      FROM beta WHERE type IN ('base_equipped','base_fired','base_expired_uncharged') GROUP BY 1 ORDER BY equipped DESC""", "Per base.")

    # ---------------------------------------------------------------- 9 store
    h("9. Store mechanics")
    table("""
      SELECT type, p['kind'] AS kind, count(*) AS uses, count(DISTINCT uid) AS testers, count(DISTINCT run_id) AS runs
      FROM beta WHERE type IN ('restock_used','redeal_used') GROUP BY 1,2 ORDER BY 1,2""")
    table("""
      SELECT uid, sum(CASE WHEN type='restock_used' THEN 1 ELSE 0 END) AS restocks,
        sum(CASE WHEN type='redeal_used' THEN 1 ELSE 0 END) AS redeals,
        sum(CASE WHEN type='purge_used' THEN 1 ELSE 0 END) AS purges,
        sum(CASE WHEN type='store_visit' THEN 1 ELSE 0 END) AS store_visits
      FROM beta GROUP BY 1 ORDER BY store_visits DESC""", "Per tester.")
    table("""
      SELECT purges, count(*) AS runs FROM (
        SELECT r.run_id, count(pu.run_id) AS purges
        FROM (SELECT DISTINCT run_id FROM beta WHERE type='run_start') r
        LEFT JOIN (SELECT run_id FROM beta WHERE type='purge_used') pu USING (run_id) GROUP BY 1)
      GROUP BY 1 ORDER BY 1""", "Purge uses per run (all runs, including 0).")
    table("""
      SELECT p['price']::INT AS purge_price, count(*) AS purges FROM beta WHERE type='purge_used' GROUP BY 1 ORDER BY 1""")
    table("""
      SELECT round(avg(p['purse']::INT),1) AS avg_purse_at_visit, round(median(p['purse']::INT)) AS median_purse,
        round(avg(p['purge_price']::INT),1) AS avg_purge_price, count(*) AS visits
      FROM beta WHERE type='store_visit'""", "Purse on arrival at the store.")

    # ---------------------------------------------------------------- 10 items
    h("10. Item behavior")
    table("""
      WITH o AS (SELECT p['item_id'] id, p['kind'] kind, sum(count) offered FROM beta WHERE type='item_offered' GROUP BY 1,2),
           b AS (SELECT p['item_id'] id, sum(count) bought, count(DISTINCT uid) buyers FROM beta WHERE type='item_bought' GROUP BY 1),
           s AS (SELECT p['item_id'] id, sum(count) skipped FROM beta WHERE type='item_skipped' GROUP BY 1)
      SELECT o.kind, o.id, o.offered, coalesce(b.bought,0) AS bought, coalesce(s.skipped,0) AS skipped_at_exit,
        coalesce(b.buyers,0) AS buyers, round(100.0*coalesce(b.bought,0)/o.offered,0) AS buy_pct
      FROM o LEFT JOIN b USING (id) LEFT JOIN s USING (id) ORDER BY buy_pct DESC, offered DESC""",
      "Buy rate = bought / offered (item_offered counts every rolled slot, restocks included). "
      "`skipped_at_exit` is per store exit, so an item left on the shelf across a restock is not double counted.")
    table("""
      SELECT p['item_id'] AS id, sum(count) AS bought, count(DISTINCT uid) AS buyers
      FROM beta WHERE type='item_bought' AND p['item_id'] NOT IN (SELECT DISTINCT p['item_id'] FROM beta WHERE type='item_offered')
      GROUP BY 1 ORDER BY 2 DESC""", "Bought but never seen in item_offered (mystery / non-shelf sources).")
    # equipped vs fired, per run
    table("""
      WITH eq AS (
        SELECT run_id, uid, unnest(string_split(p['pillars'], ',') || string_split(p['bases'], ',') || [p['same_power']]) AS id
        FROM beta WHERE type='deal_start'),
      eqr AS (SELECT DISTINCT run_id, uid, id FROM eq WHERE id <> '-'),
      fr AS (SELECT DISTINCT run_id, p['item_id'] AS id FROM beta WHERE type='item_fired')
      SELECT eqr.id, count(DISTINCT eqr.run_id) AS runs_equipped, count(DISTINCT eqr.uid) AS testers,
        count(DISTINCT fr.run_id) AS runs_fired,
        count(DISTINCT eqr.run_id) - count(DISTINCT fr.run_id) AS runs_equipped_never_fired
      FROM eqr LEFT JOIN fr ON fr.run_id=eqr.run_id AND fr.id=eqr.id
      GROUP BY 1 ORDER BY runs_equipped_never_fired DESC, runs_equipped DESC""",
      "Pillars / bases / same-powers equipped at some deal_start of a run vs. whether item_fired ever recorded that id in the same run.")
    table("""
      SELECT p['item_class'] AS item_class, p['item_id'] AS id, sum(count) AS fires, count(DISTINCT run_id) AS runs, count(DISTINCT uid) AS testers
      FROM beta WHERE type='item_fired' GROUP BY 1,2 ORDER BY 1, fires DESC""", "Everything that fired.")
    table("""
      SELECT p['sticker_id'] AS sticker,
        sum(CASE WHEN p['outcome']='fired' THEN count ELSE 0 END) AS fired,
        sum(CASE WHEN p['outcome']='converted' THEN count ELSE 0 END) AS converted,
        round(100.0*sum(CASE WHEN p['outcome']='converted' THEN count ELSE 0 END)/sum(count),0) AS converted_pct,
        count(DISTINCT uid) AS testers
      FROM beta WHERE type='conditional_outcome' GROUP BY 1 ORDER BY sum(count) DESC""", "Conditional stickers: fired vs converted to curse.")

    # ---------------------------------------------------------------- 11 extras
    h("11. Other things that stand out")
    table("""
      SELECT p['phase'] AS phase, count(*) AS events, count(DISTINCT uid) AS testers, string_agg(DISTINCT p['step'], ',') AS steps
      FROM beta WHERE type='tutorial' GROUP BY 1 ORDER BY 1""", "Tutorial lifecycle.")
    table("""
      SELECT uid, string_agg(p['phase'] || coalesce(':' || p['step'], ''), ' ' ORDER BY ts, p['step']::INT) AS tutorial_trail
      FROM beta WHERE type='tutorial' GROUP BY 1""")
    table("""
      SELECT type, count(*) AS n, count(DISTINCT uid) AS testers, round(avg(p['seconds']::INT)/60.0,1) AS avg_minutes
      FROM beta WHERE type LIKE 'milestone%' GROUP BY 1 ORDER BY 1""", "Milestones (once per install; minutes only for time_to_first_climb).")
    table("""
      SELECT p['character'] AS character, p['event'] AS event, count(*) AS n, count(DISTINCT uid) AS testers
      FROM beta WHERE type='mystery_choice' GROUP BY 1,2 ORDER BY 1,3 DESC""", "Mystery outcomes.")
    table("""
      SELECT p['same_power'] AS same_power, count(*) AS run_ends, sum(CASE WHEN p['outcome']='win' THEN 1 ELSE 0 END) AS wins
      FROM beta WHERE type='run_end' GROUP BY 1 ORDER BY 2 DESC""", "Same-power held at run end.")
    table("""
      SELECT p['outcome'] AS outcome, round(avg(p['deck_size']::INT),1) AS avg_deck_size,
        round(avg(p['sticker_count']::INT),1) AS avg_stickers, round(avg(p['curse_count']::INT),1) AS avg_curses, count(*) AS runs
      FROM beta WHERE type='run_end' GROUP BY 1""", "Final deck composition by outcome.")
    table("""
      SELECT build, count(DISTINCT uid) AS testers, sum(count) AS signals, min(ts)::date AS first_seen, max(ts)::date AS last_seen
      FROM beta GROUP BY 1 ORDER BY 1""", "Builds seen in this population.")
    table("""
      SELECT p['node_type'] AS node_type, count(*) AS deals, round(100.0*sum(CASE WHEN p['won']='1' THEN 1 ELSE 0 END)/count(*),1) AS win_pct
      FROM beta WHERE type='deal_end' GROUP BY 1 ORDER BY 2 DESC""", "Deal outcomes by map node type.")

    print("\n".join(out))

if __name__ == "__main__":
    main(sys.argv[1:])
