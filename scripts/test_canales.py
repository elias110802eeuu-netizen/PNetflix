#!/usr/bin/env python3
"""What goes where in Live TV: python3 scripts/test_canales.py"""
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).parent))
from canales import allowed, is_nonstop, theme  # noqa: E402
from guia_deportes import sport_in  # noqa: E402

THEMES = [
    ("Inazuma Eleven", "Anime", "animacion"),
    ("Captain Tsubasa", "Anime & Gaming", "animacion"),
    ("Dragon Ball Z", "Anime", "animacion"),
    ("Hot Wheels Action", "Kids", "animacion"),
    ("South Park", "Comedy", "animacion"),
    ("iCarly", "Infantil", "infantil"),
    ("UFC", "Entertainment", "deportes"),
    ("FIFA+", "Deportes", "deportes"),
    ("Real Madrid TV", "", "deportes"),
    ("Top Gear", "Motor Sports", "entretenimiento"),
    ("World Poker Tour", "Sports", "entretenimiento"),
    ("Kickboxer Channel", "Movies", "cine"),
    ("CSI: Miami", "Crime", "series"),
]
SPORTS = [
    ("deportes", "LaLiga: Real Madrid vs Getafe", "futbol"),
    ("deportes", "Bundesliga Highlights", "futbol"),
    ("deportes", "NFL Daily", "americano"),
    ("deportes", "Cricket Highlights: BBL", "cricket"),
    ("deportes", "2026 Laver Cup Tennis", "tenis"),
    ("general", "Premier League: Arsenal vs Chelsea", "futbol"),
    ("general", "Un país para comérselo: Barcelona", ""),
    ("animacion", "Inazuma Eleven: El fútbol vs el mal", ""),
    ("cine", "Kickboxer: Venganza", ""),
]


def main():
    for name, group, wanted in THEMES:
        assert theme(name, group) == wanted, (name, theme(name, group))
    for kind, title, wanted in SPORTS:
        assert sport_in(kind, title, "") == wanted, (title, sport_in(kind, title, ""))
    rows = lambda *titles: [[0, 0, title, "", ""] for title in titles]
    cartoon = {"name": "Inazuma Eleven", "theme": "animacion"}
    assert is_nonstop(cartoon, rows(*(f"Inazuma Eleven - Episodio {n}" for n in range(6))))
    mixed = {"name": "La 1", "theme": "general"}
    assert not is_nonstop(mixed, rows("Telediario", "Cine", "El tiempo", "Corazón"))
    assert not allowed("ESPN", "https://a.example.com/x.m3u8")
    assert not allowed("Canal 9", "http://a.example.com:8080/live/user/pass/12.ts")
    assert allowed("ESPN8: The Ocho", "https://a.example.com/x.m3u8")
    print("ok")


main()
