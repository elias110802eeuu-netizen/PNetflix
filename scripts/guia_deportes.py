#!/usr/bin/env python3
"""The programme guide of the hand-picked sports channels, for canales.py.

Reads the public guides of the services that carry each free channel and
keeps the next two days of ours. Each service has its own running order, so a
channel is paired with the guide of the very feed the app plays; the pairs
were checked against the picture. A channel without a pair has no guide,
which is better than a wrong one.
"""
import datetime as dt
import gzip
import re
import sys
import time
import unicodedata
import urllib.request
import xml.etree.ElementTree as ET

BASE = "https://i.mjh.nz/"
SAM, ROKU, PLEX = "SamsungTVPlus/{}", "Roku/all", "Plex/us"

# channel in assets/listas/deporte_gratis.m3u: (guide, channel in it)
PAIRS = {
    "fifa-es": (SAM.format("mx"), "MXBC300013KY"),
    "fifa-esp": (SAM.format("es"), "ESBC2700009B4"),
    "bein-es": (SAM.format("us"), "US2700004DX"),
    "redbull-es": (SAM.format("mx"), "MX15000015O"),
    "fifa": (SAM.format("us"), "USBD12000255B"),
    "fifa-fem": (SAM.format("gb"), "GB3800009F0"),
    "bein": (SAM.format("us"), "USAJ4300001Q7"),
    "golazo": (SAM.format("us"), "US100000704"),
    "realmadrid": (SAM.format("gb"), "GB3800010LT"),
    "talksport": (SAM.format("gb"), "GB30003577"),
    "nbc": (SAM.format("us"), "USBD420002446"),
    "fubo": (SAM.format("us"), "USAJ2200023Z0"),
    "draftkings": (SAM.format("us"), "USBD700013BW"),
    "ocho": (SAM.format("us"), "US34000040T"),
    "acc": (ROKU, "409951b52fa75a1684ba8efe5b724e91"),
    "pac12": (SAM.format("us"), "USBA300034DB"),
    "stadium": (SAM.format("us"), "USAJ3504705A"),
    "rally": (SAM.format("gb"), "GB51000026A"),
    "racer": (SAM.format("us"), "USBD1700019RN"),
    "nhra": (ROKU, "82bd10ceb52152a7adb6bdc5d776e794"),
    "floracing": (ROKU, "58e6bfd1c4819af32ead547dbc82e1f8"),
    "monsterjam": (SAM.format("us"), "US44000290Q"),
    "swerve": (ROKU, "8c48bcf59acd57779977b83a41fac919"),
    "pga": (SAM.format("us"), "US400001M2"),
    "pickleball": (SAM.format("us"), "USBD4200016QR"),
    "billiard": (SAM.format("us"), "USBD12000183X"),
    "fuel": (ROKU, "10b859e5e8a1e710680c11dfdfb85c11"),
    "strongman": (SAM.format("gb"), "GBBC90001089"),
    "unbeaten": (ROKU, "98cafb7f4b01848a967fda4bd2225bd7"),
    "ftf": (PLEX, "605a309dc5acdc002c7a20aa"),
}

# What a programme is about, whatever channel it is on. First match wins.
SPORTS = [
    ("esports", r"\be-sports\b|league of legends|counter.?strike|fortnite|valorant|\bdota\b"),
    ("fuerza", r"strongman|strongest man|powerlifting|arm wrestling|halterofilia"),
    ("americano", r"\bnfl\b|college football|super bowl|\bbowl\b.*\bvs?\b|quarterback|touchdown|football in 60|futbol americano|big ten football"),
    ("rugby", r"\brugby\b|six nations|super league\b.*\bvs?\b"),
    ("contacto", r"\bbox(ing|eo)\b|\bmma\b|\bufc\b|\bpfl\b|\bbkb\b|\bkotc\b|bare knuckle|kickbox|muay thai|wrestling|\bwwe\b|\baew\b|lucha libre|knockout|\bfight(s|er|ers| night)?\b|jiu.?jitsu|karate|\bjudo\b|brawling"),
    ("motor", r"grand prix|\bgp\b|formula (1|one|uno|e|2|3)\b|\bf1\b|motogp|moto[23]\b|nascar|indycar|\brally|\bwrc\b|\bracing\b|\bracer\b|\brace cars?\b|drift|dragster|nhra|supercross|motocross|monster jam|le mans|karting|motorsport|auto show|auction show|superbike"),
    ("tenis", r"\btenn?is\b|roland garros|wimbledon|\batp\b|\bwta\b|copa davis|davis cup"),
    ("raqueta", r"pickleball|\bpadel\b|badminton|squash|table tennis|ping pong|racquet"),
    ("baloncesto", r"basketball|baloncesto|\bnba\b|\bwnba\b|\bfiba\b|\b3x3\b|liga endesa|liga acb|euroliga|euroleague"),
    ("beisbol", r"baseball|softball|beisbol|\bmlb\b"),
    ("cricket", r"cricket|criquet|\bt20\b|twenty20"),
    ("golf", r"\bgolf\b|\bpga\b|tiger woods|ryder cup"),
    ("hockey", r"hockey|\bnhl\b"),
    ("voleibol", r"volley|voleibol|footvolley"),
    ("ciclismo", r"cycling|ciclismo|tour de france|giro d.italia|vuelta a espana|\buci\b"),
    ("billar", r"billiard|billar|snooker|\b(8|9|10)-ball\b"),
    ("extremo", r"\bsurf|skate|snowboard|\bski(ing|s)?\b|\bbmx\b|freeride|climb|escalad|parapente|paraglid|wingsuit|cliff div|mountain bik|\bmtb\b|parkour|kayak|red bull"),
    ("futbol", r"soccer|\bfutbol\b|\bfutebol\b|\bfifa\b|champions league|premier league|la ?liga|\bliga\b|serie a\b|bundesliga|ligue 1|copa (del rey|america|libertadores|mundial)|world cup|europa league|\buefa\b|\bcaf\b|\bmls\b|\befl\b|footy|golazo|\bepl\b|real madrid|barca|libertadores|sudamericana"),
]
SPORTS = [(name, re.compile(rx)) for name, rx in SPORTS]


def plain(text):
    text = unicodedata.normalize("NFD", text.lower())
    return "".join(c for c in text if unicodedata.category(c) != "Mn")


def sport_of(title, desc):
    for text in (plain(title), plain(desc)):
        for name, rx in SPORTS:
            if rx.search(text):
                return name
    return ""


VERSUS = re.compile(r"\w\.? (vs?\.?|contra) \w|\w ?[-–] ?\w.*(jornada|directo|\blive\b)")


def sport_in(theme, title, desc):
    """The sport a programme broadcasts, given what kind of channel it is on.

    Words are not enough: a cartoon, a film or a talk about Barcelona says
    "football" too. Only sports channels are taken at their word. A general
    or news channel has to be showing a match, and fiction never does."""
    if theme == "deportes":
        return sport_of(title, desc)
    if theme in ("general", "noticias") and VERSUS.search(plain(title)):
        return sport_of(title, "")
    return ""


def fetch(guide):
    for attempt in range(4):
        try:
            request = urllib.request.Request(
                f"{BASE}{guide}.xml.gz", headers={"User-Agent": "Mozilla/5.0"}
            )
            with urllib.request.urlopen(request, timeout=60) as answer:
                return ET.fromstring(gzip.decompress(answer.read()))
        except Exception as error:  # a public server having a bad minute
            print(f"{guide}: {error}", file=sys.stderr)
            time.sleep(5 * (attempt + 1))
    return None


def minutes(stamp):
    return int(dt.datetime.strptime(stamp, "%Y%m%d%H%M%S %z").timestamp() // 60)


def words(text):
    return re.sub(r"\s+", " ", text or "").strip()


def programme(node):
    title, sub = words(node.findtext("title")), words(node.findtext("sub-title"))
    desc = words(node.findtext("desc"))
    if plain(desc) in ("no information", "tba.", "tba"):
        desc = ""
    # Some guides call everything "Episode 1" and say what it is below.
    if re.fullmatch(r"(?i)(episode|episodio) \d+|to be announced", title) and desc:
        title, desc = re.split(r"(?<=[^A-Z.][.!?]) ", desc, maxsplit=1)[0][:110], desc
    elif sub and plain(sub) not in plain(title):
        title = f"{title}: {sub}"
    if not title or re.search(r"(?i)filler|information is not yet available", title):
        return None
    return title[:160], desc[:220]


def build():
    """The next two days of every channel in PAIRS."""
    now = int(time.time() // 60)
    guides, channels = {}, {}
    for key, (guide, wanted) in PAIRS.items():
        if guide not in guides:
            guides[guide] = fetch(guide)
        root = guides[guide]
        if root is None:
            continue
        found = [
            entry
            for node in root.iter("programme")
            if node.get("channel") == wanted or node.get("channel").endswith(f"-{wanted}")
            if (entry := read(node, now, now + 48 * 60))
        ]
        if found:
            channels[key] = sorted(found)
        else:
            print(f"{key}: no programmes", file=sys.stderr)
    return channels


def read(node, now, until):
    start, stop = minutes(node.get("start")), minutes(node.get("stop"))
    entry = programme(node)
    if entry is None or stop <= now or start > until:
        return None
    return [start, stop, *entry, sport_of(*entry)]


def xmltv(data, now, until):
    """Any other guide, by its own channel names."""
    channels = {}
    for node in ET.fromstring(data).iter("programme") if data else ():
        entry = read(node, now, until)
        if entry:
            channels.setdefault(node.get("channel"), []).append(entry)
    return {key: sorted(rows) for key, rows in channels.items()}
