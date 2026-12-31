#!/usr/bin/env python3
"""How a fixture is read: python3 scripts/test_partidos.py"""
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).parent))
import partidos  # noqa: E402

GAME = {"idEvent": "1", "strTimestamp": "2027-01-02T20:00:00", "strHomeTeam": "Espanyol",
        "strAwayTeam": "Barcelona", "strEvent": "Espanyol vs Barcelona", "strStatus": "NS"}


def main():
    read = lambda sport="futbol", **changes: partidos.row_of(GAME | changes, sport, "L")
    row = read()
    assert row[1:7] == [1798920000 // 60, 1, "futbol", "L", "Espanyol", "Barcelona"], row
    assert read(strPostponed="yes") is None
    assert read(strStatus="FT") is None
    assert read(strTimestamp="") is None
    assert read(strTimestamp="2027-01-02T00:00:00")[2] == 0
    assert read("baloncesto", strTimestamp="2027-01-02T00:00:00")[2] == 1
    race = read("motor", strHomeTeam=None, strAwayTeam=None, strEvent="Bahrain Grand Prix")
    assert race[5:] == ["", "", "Bahrain Grand Prix"], race
    assert partidos.in_time(row, row[1] + 60) and not partidos.in_time(row, row[1] + 300)
    assert not partidos.in_time(row, row[1] - 30 * 24 * 60)

    partidos.BUDGET = -1
    try:
        partidos.ask("x")
        raise AssertionError("asked with no time left")
    except partidos.Unavailable as problem:
        assert "out of time" in str(problem)

    asked = []
    partidos.ask = lambda path: asked.append(path) or [{**GAME, "strSeason": "2026-2027", "intRound": "18"}]
    partidos.events_of(4335, None)
    assert [p.split("&")[1] for p in asked[1:]] == ["r=18", "r=19"], asked

    def half(path):
        if "r=19" in path:
            raise partidos.Unavailable(path)
        return [{**GAME, "strSeason": "2026-2027", "intRound": "18"}]

    partidos.ask = half
    events, is_whole = partidos.events_of(4335, None)
    assert len(events) == 2 and not is_whole
    print("ok")


main()
