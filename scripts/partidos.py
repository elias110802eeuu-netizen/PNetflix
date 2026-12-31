#!/usr/bin/env python3
"""The matches of the next days, for the "Matches" page of Live TV.

    scripts/partidos.py <output folder> [--previous <folder>]

Fixtures come from TheSportsDB (thesportsdb.com). Only its text is used: the
licence of most badges there is not confirmed. What does not answer is
filled in with the matches of the last run.

Writes partidos.json: [id, start in minutes, whether the hour is known, sport,
competition, home, away, title].
"""
import argparse
import datetime
import json
import os
import pathlib
import sys
import time
import urllib.error
import urllib.request

KEY = os.environ.get("SPORTSDB_KEY") or "123"
API = f"https://www.thesportsdb.com/api/v1/json/{KEY}"
PAUSE = 4  # seconds: quicker than this is answered with "too many requests"
DAYS = 10
BUDGET = 12 * 60  # seconds: the channels wait for this to be published

# Our sport, its number there, its name here.
LEAGUES = [
    ("futbol", 4335, "LaLiga"),
    ("futbol", 4400, "LaLiga 2"),
    ("futbol", 4483, "Copa del Rey"),
    ("futbol", 4480, "Champions League"),
    ("futbol", 4481, "Europa League"),
    ("futbol", 5071, "Conference League"),
    ("futbol", 4328, "Premier League"),
    ("futbol", 4332, "Serie A"),
    ("futbol", 4331, "Bundesliga"),
    ("futbol", 4334, "Ligue 1"),
    ("futbol", 4350, "Liga MX"),
    ("futbol", 4346, "MLS"),
    ("futbol", 4406, "Liga Argentina"),
    ("futbol", 4351, "Brasileirão"),
    ("futbol", 4497, "Liga Colombiana"),
    ("futbol", 4501, "Copa Libertadores"),
    ("baloncesto", 4387, "NBA"),
    ("baloncesto", 4408, "Liga ACB"),
    ("baloncesto", 4546, "Euroliga"),
    ("americano", 4391, "NFL"),
    ("hockey", 4380, "NHL"),
    ("motor", 4370, "Fórmula 1"),
    ("motor", 4407, "MotoGP"),
    ("contacto", 4443, "UFC"),
]
OVER = {"FT", "AET", "PEN", "AOT", "Match Finished", "Match Cancelled", "CANC", "PST", "ABD"}


class Unavailable(Exception):
    pass


started = time.monotonic()


def ask(path):
    problem = "out of time"
    for wait in (0, 25, 45):
        if time.monotonic() - started + wait > BUDGET:
            break
        time.sleep(wait + PAUSE)
        try:
            request = urllib.request.Request(f"{API}/{path}", headers={"User-Agent": "Mozilla/5.0"})
            with urllib.request.urlopen(request, timeout=25) as answer:
                return (json.load(answer) or {}).get("events") or []
        except (OSError, ValueError) as error:
            problem = error
    raise Unavailable(f"{path}: {problem}")


def events_of(number, today):
    """The round being played and the one after it, and whether all of it
    came. The free access answers a whole round, but only three matches for a
    day."""
    coming = ask(f"eventsnextleague.php?id={number}")
    if not coming:
        return [], True
    season = coming[0]["strSeason"]
    turn = int(coming[0].get("intRound") or 0)
    if turn:
        # Above a hundred are the names of knockout rounds, not a count.
        turns = [turn, turn + 1] if turn < 100 else [turn]
        paths = [f"eventsround.php?id={number}&r={n}&s={season}" for n in turns]
    else:
        days = [today + datetime.timedelta(days=n) for n in range(7)]
        paths = [f"eventsday.php?d={day}&l={number}" for day in days]
    found, is_whole = list(coming), True
    for path in paths:
        try:
            found += ask(path)
        except Unavailable as problem:
            print("no answer,", problem, flush=True)
            is_whole = False
    return found, is_whole


def row_of(event, sport, league):
    """The match as the app reads it, or None when it has no use there."""
    if event.get("strPostponed") == "yes" or event.get("strStatus") in OVER:
        return None
    stamp = event.get("strTimestamp") or f"{event.get('dateEvent')}T{event.get('strTime') or '00:00:00'}"
    try:
        start = datetime.datetime.fromisoformat(stamp[:19]).replace(tzinfo=datetime.timezone.utc)
    except ValueError:
        return None
    # Midnight is how a missing hour is written; for games in America at
    # seven in the evening it is also a real one.
    midnight = (start.hour, start.minute) == (0, 0)
    timed = not midnight or sport in ("baloncesto", "americano", "hockey")
    home, away = event.get("strHomeTeam") or "", event.get("strAwayTeam") or ""
    return [str(event["idEvent"]), int(start.timestamp() // 60), int(timed), sport, league,
            home if away else "", away if home else "", event.get("strEvent") or ""]


def in_time(row, now):
    return now - 3 * 60 <= row[1] <= now + DAYS * 24 * 60


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("out", type=pathlib.Path)
    parser.add_argument("--previous", type=pathlib.Path)
    options = parser.parse_args()

    old = options.previous / "partidos.json" if options.previous else None
    before = json.loads(old.read_text(encoding="utf-8"))["matches"] if old and old.exists() else []
    now = int(time.time() // 60)
    today = datetime.datetime.now(datetime.timezone.utc).date()
    matches, answered = {}, 0
    # Not always the same ones last, where the time may run out.
    turn = now // (4 * 60) * 7 % len(LEAGUES)
    for sport, number, league in LEAGUES[turn:] + LEAGUES[:turn]:
        try:
            events, is_whole = events_of(number, today)
            answered += 1
        except Unavailable as problem:
            print("no answer,", problem, flush=True)
            events, is_whole = [], False
        theirs = {e.get("strLeague") for e in events}
        rows = [] if is_whole else [r for r in before if r[4] == league]
        rows += [row_of(e, sport, league) for e in events]
        rows = [r for r in rows if r and in_time(r, now)]
        matches |= {r[0]: r for r in rows}
        print(f"{league}: {len({r[0] for r in rows})} {theirs}", flush=True)
    if not answered:
        sys.exit("no competition answered")
    options.out.mkdir(parents=True, exist_ok=True)
    listed = sorted(matches.values(), key=lambda r: r[1])
    (options.out / "partidos.json").write_text(
        json.dumps({"at": now, "matches": listed}, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
    print(len(listed), "matches from", answered, "of", len(LEAGUES), "competitions")


if __name__ == "__main__":
    main()
