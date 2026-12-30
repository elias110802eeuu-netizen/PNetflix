#!/usr/bin/env python3
"""Builds the Live TV of the app: its channels, how steady each is, and what is on.

    scripts/canales.py <output folder> [--previous <folder>] [--no-probe]

Only television that is free to watch: channels that broadcast openly on the
internet, and the free services with ads (Pluto TV, Samsung TV Plus). Public
lists mix these with pay channels rebroadcast without permission; those are
left out by name, by server and by the shape of their address.

Writes canales.json, one guia/<country>.json each, and estado.json, which
remembers how every address answered in the last checks.
"""
import argparse
import collections
import concurrent.futures
import gzip
import json
import pathlib
import re
import subprocess
import sys
import time
import urllib.parse
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).parent))
import guia_deportes as sports  # noqa: E402

ROOT = pathlib.Path(__file__).parent.parent
AGENT = "VLC/3.0.20 LibVLC/3.0.20"  # the app's own, so the answer is the same

SPANISH = "ES MX AR CO CL PE VE EC DO PR CU GT HN SV NI CR PA BO PY UY".split()
COUNTRIES = SPANISH + "US GB CA IE AU PT BR FR BE CH IT DE AT NL".split()
LANGUAGE = {
    **dict.fromkeys(SPANISH, "es"),
    **dict.fromkeys("US GB CA IE AU".split(), "en"),
    **dict.fromkeys("PT BR".split(), "pt"),
    **dict.fromkeys("FR BE".split(), "fr"),
    **dict.fromkeys("DE AT CH".split(), "de"),
    "IT": "it",
    "NL": "nl",
}

# ── What does not go in ──────────────────────────────────────────────────
PAY = re.compile(
    r"\b(espn(?!8)\w*|sky ?(sports?|cinema|atlantic|uno|arte|one|max|witness|nature|crime|premier\w*|movies|f1|bundesliga)|"
    r"be?in ?(?!sports? xtra)(sports?)?( \d+| hd| max.*|)$|dazn|hbo\w*|cinemax|showtime|starz|encore|epix|mgm\+|"
    r"canal ?\+.*|movistar.*|m\+.*|vamos|gol play|laliga tv.*|liga de campeones|eurosport.*|fox sports.*|fs[12]|tnt.*|tbs|tudn|"
    r"nfl (network|redzone)|nba tv|mlb network|nhl network|tennis channel|golf channel|win ?sports.*|win\+.*|directv.*|dsports.*|"
    r"disney.*|nickelodeon|nick jr.*|nicktoons|cartoon network.*|boomerang|discovery.*|animal planet|national geographic.*|nat ?geo.*|"
    r"history( channel.*| hd| 2|)$|a&e|amc|axn.*|syfy.*|fx\w*|star (channel|life|plus|movies).*|universal (tv|channel|premiere|cinema).*|warner.*|"
    r"sony (channel|movies|entertainment).*|comedy central.*|paramount network.*|mtv( hd|)$|vh1|bt sport.*|supersport.*|telecine.*|premiere.*|sportv.*|combate|"
    r"rmc sport.*|ocs.*|cin[eé]\+.*|usa network|bravo|lifetime|hallmark.*|cnn( en español| international|)$|msnbc|fox news.*|cnbc|bloomberg original.*|"
    r"star ?plus|rede globo|tv globo.*|bbc (earth|first)|bicolor\+.*|canal j|film & arts|bandamax|telehit|tnt sports.*|tyc sports|claro sports|afizzionados|golden.*|de pel[ií]cula.*|las estrellas|azteca (uno|7).*|distrito comedia|playboy.*|venus|hustler.*|vivid.*|penthouse.*)\b",
    re.I,
)
HOSTS = re.compile(
    r"cdn-redge|onnethn|team-tv|rundle\.tv|workers\.dev|hopslan|klicgo|pontiscloud|github\.io|bitred|myplaytv|tangotv|ektv|pishow|bozztv|skygo\.mn|antik\.sk|smartplaytv|aynaott|ranapkz|wns\.live|antenaplay|telewebion|dethich|"
    r"iptvperu|giatv|enhdtv|klowdtv|mx-cd|githubusercontent|televizor|warnermedia|moveonjoy|tvpass|thetvapp|streamlink|xyz$|"
    r"\.ru$|\.ir$|dens\.tv|live-tv\.cloud|jmp2\.uk|tinyurl|bit\.ly|ngrok|duckdns|ddns|no-ip|hopto|zapto|servehttp|youtube|dailymotion|twitch",
    re.I,
)
# http://server:8080/live/user/password/1234.ts and its variations.
RESOLD = re.compile(r"/(live|play|movie)/[^/]+/[^/]+/\d+|/\w+/\w+/\d+(\.ts)?$|username=|/play/a\w{3}/|:\d{4,5}/(?!hls|live/\w+/playlist)", re.I)


def allowed(name, url):
    parts = urllib.parse.urlsplit(url)
    host = parts.hostname or ""
    return not (
        PAY.search(name)
        or not re.search(r"[a-z]", host)
        or HOSTS.search(host)
        or RESOLD.search(url)
        or re.search(r"[\[\]{}]", url)
    )


# ── What each is about ───────────────────────────────────────────────────
#
# A channel is filed by what it is, never by what its programmes mention: a
# cartoon about football is a cartoon, and a film about a boxer is a film.

# Cartoons and anime by name, since services file them under Kids, Comedy...
CARTOON = re.compile(
    r"\banim(e|ation|ated|aci[oó]n|ado|ados)\b|\btoons?\b|cartoon|kartoon|dibujos|supertoons|nicktoons|toongoggles|energeek|l.[eé]ponge|tortues ninja|max & ruby|crunchyroll|retrocrush|hidive|"
    r"naruto|boruto|one piece|dragon ball|inuyasha|sailor moon|slam dunk|captain tsubasa|inazuma|supercampeones|oliver y benji|"
    r"caballeros del zod|saint seiya|death note|hunter x|jojo|detective conan|lupin|yu-?gi-?oh|pok[eé]mon|digimon|bleach|"
    r"south park|la familia del barrio|daria\b|beavis|family guy|padre de familia|simpson|futurama|american dad|rick (and|y) morty|"
    r"bob esponja|spongebob|rugrats|hey arnold|padrinos m[aá]gicos|tortugas ninja|totally turtles|avatar|dora\b|paw patrol|patrulla|"
    r"pitufo|smurf|garfield|inspector gadget|go go gadget|sonic\b|super mario|transformers|johnny test|slugterra|rabbids|grizzy|"
    r"masha|peppa|pocoy|pingu|maya|caillou|arthur|heidi|winx|monster high|strawberry shortcake|rosita fresita|barbie|"
    r"mr\.? bean.*anim|dennis (and|&) gnasher|ducktv|duck ?tv|[eé]rase una vez|lego\b|my little pony|bakugan|he-man|she-ra|"
    r"tom (and|y) jerry|looney|scooby|popeye|woody|pantera rosa|pink panther|3 mellizas|tayo|baby shark|looloo|car city|"
    r"cry babies|hot wheels|mattel|rainbow ruby|rev and roll|zoomoo|pluto tv junior|nick jr|nickelodeon cl[aá]sico|nick cl[aá]sico",
    re.I,
)
# In a Kids group, but with real people.
LIVE_ACTION = re.compile(
    r"icarly|victorious|zoey|big time rush|h2o|kenan|\bteen\b|ninja kidz|ryan|blippi|barney|mister rogers|sesame|s[eé]samo|"
    r"teletubbies|baby einstein|reino infantil|happykids|movie|moonbug|pippi|pocket\.?watch|little stars|sensical|all babies|"
    r"y2kids|90.?s kids|pbs|clan|sabrina|nickelodeon en espa|nick en espa|nickelodeon pluto|video game",
    re.I,
)
# Filed under sports by the services, and not a sport: car shows, fishing and
# hunting, poker, contests.
NOT_SPORT = [
    ("documentales", re.compile(r"meateater|field (&|and) stream|fish|nautical|pesca|caza\b|outdoor", re.I)),
    ("entretenimiento", re.compile(r"carwow|donut|carz|hagerty|top gear|turbo|tv cars|petrolhead|poker|ninja warrior|people are awesome|wipeout", re.I)),
    ("noticias", re.compile(r"\bnoticias\b|\bnews\b(?!.*sport)(?<!sports news)|on your side", re.I)),
]
GAMING = re.compile(r"team liquid|pixel world|bizaar|tokus|dungeons|gaming|video game|minecraft|twitch", re.I)
# Sport by the channel's own name: a word of its own, not part of a title.
SPORT_NAME = re.compile(
    r"\bsports?\b|\bdeport\w*|\besports?\d*\b|\bufc\b|\bpfl\b|\bwwe\b|\baew\b|\bmma\b|\bnba\b|\bnfl\b|\bmlb\b|\bnhl\b|\bfifa\b|\bpga\b|"
    r"\bgolf\b|\btennis\b|\btenis\b|\bboxing\b|\bboxeo\b|\bkickboxing\b|\bwrestling\b|\blucha\b|\bracing\b|\brally\b|\bracer\b|\bmotor ?sport|"
    r"\bbilliard|\bpickleball\b|\bcricket\b|\bsoccer\b|\bf[uú]tbol\b|\bfutebol\b|\bfussball\b|\bcalcio\b|real madrid tv|bar[cç]a|"
    r"\bstrongman\b|\bnhra\b|\bsurf|\bcycling\b|\brugby\b|\bmotogp\b|red bull tv|bein|\bgolazo\b",
    re.I,
)

THEMES = [
    ("deportes", r"sport|deport|esport|football|racing"),
    ("noticias", r"news|noticia|nachricht|informativ|weather|business|legislat|opinion|actualit"),
    ("animacion", r"^animation$|^anime$"),
    ("infantil", r"kid|infantil|ni[nñ]o|child|teen|kinder|jeunesse|bambin|crian"),
    ("cine", r"movie|pel[ií]cula|cine\b|cinema|film|kino"),
    ("musica", r"music|m[uú]sica|musik|mtv en pluto|ambian|musique"),
    ("documentales", r"document|science|ciencia|nature|naturaleza|history|histor|curiosidad|cultur|animals|wissen|travel|viaje|education|outdoor|natur|scien"),
    ("series", r"series|serie|drama|sci-fi|crime|crimen|polic|misterio|novela|western|classic|retro|comed|humor|sitcom|investigaci|paranormal|horror|krimi|ciencia fic|corea"),
    ("religion", r"relig"),
    ("entretenimiento", r"entertain|entreten|reality|competen|game|gaming|lifestyle|estilo|home|food|cocina|cooking|daytime|unterhalt|divert|shop|comp[eé]tition|auto|family|p[oó]dcast|relax|geek"),
]
THEMES = [(name, re.compile(rx, re.I)) for name, rx in THEMES]
FICTION = ("cine", "series", "animacion", "infantil")


def theme(name, *labels):
    """What the channel [name] is, filed by its source under [labels]."""
    if re.search(r"\be-?sports\b", name, re.I):
        return "deportes"
    if GAMING.search(name):
        return "entretenimiento"
    found = "general"
    for label in labels:
        found = next((t for t, rx in THEMES if rx.search(label or "")), found)
        if found != "general":
            break
    anime = any(re.search(r"\banime\b|animation|south park", label or "", re.I) for label in labels)
    kids = found == "infantil"
    if anime or (CARTOON.search(name) and not (kids and LIVE_ACTION.search(name))):
        # "Animal", "Avatar" the film... only where cartoons are filed.
        if anime or kids or found in ("series", "entretenimiento", "general", "animacion"):
            return "animacion"
    if kids and any(re.search(r"kids|ni[nñ]os|infantil$", l or "", re.I) for l in labels) and not LIVE_ACTION.search(name):
        return "infantil"
    if found == "deportes" or (found not in FICTION and SPORT_NAME.search(name)):
        return next((t for t, rx in NOT_SPORT if rx.search(name)), "deportes")
    if found == "general":
        return next((t for t, rx in THEMES if rx.search(name)), "general")
    return found


# Channels named after what they are, not after a programme.
BRAND = re.compile(
    r"pluto tv|stingray|\bwn\b|^ion\b|series k|k-?drama|^u&|nosey|tastemade|vault|electric now|nature ?time|fireplace|"
    r"haunt tv|mystery tv|universal crime|crime 24|todo (crimen|drama)|cw gold|sitcoms|^historia$|rakuten|rtve|freetv|sony one dram",
    re.I,
)
NUMBERING = re.compile(
    r"\s*([:|(\[/–—]| - |,? ?\b(s|t)\d+|\b(season|temporada|episodio|episode|cap[ií]tulo|ep|part|parte)\b\.? ?\d*|\d+x\d+).*$", re.I
)


def is_nonstop(item, rows):
    """Whether the channel shows a single programme round the clock."""
    if item["theme"] in ("deportes", "noticias", "musica", "religion", "cine") or len(rows) < 4:
        return False
    if BRAND.search(item["name"]):
        return False
    names = collections.Counter(key_of(NUMBERING.sub("", row[2])) for row in rows)
    title, times = names.most_common(1)[0]
    own = key_of(item["name"])
    if len(title) < 3 or not own:
        return False
    # Its own name nearly always, or any one name always.
    same = title in own or own in title
    return times >= len(rows) * (0.6 if same else 0.95)


# ── Reading the sources ──────────────────────────────────────────────────
def get(url, unzip=False):
    for attempt in range(4):
        try:
            request = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0"})
            with urllib.request.urlopen(request, timeout=90) as answer:
                data = answer.read()
            return gzip.decompress(data) if unzip else data
        except Exception as error:
            print(f"{url}: {error}", file=sys.stderr)
            time.sleep(6 * (attempt + 1))
    return None


def key_of(name):
    name = re.sub(r"\(.*?\)|\[.*?\]", " ", sports.plain(name))
    name = re.sub(r"\b(hd|fhd|uhd|4k|sd|tv|canal|channel|pluto|the)\b", " ", name)
    return re.sub(r"[^a-z0-9+&]+", "", name) or sports.plain(name)


def channel(ident, name, country, theme, **more):
    return {
        "id": ident, "name": name.strip(), "logo": "", "country": country,
        "lang": LANGUAGE.get(country, ""), "theme": theme, "urls": [], "official": False,
        "geo": False, "programs": [], "sport": "", **more,
    }


def ours():
    """The hand-picked sports list, each paired with its guide."""
    text = (ROOT / "assets/listas/deporte_gratis.m3u").read_text(encoding="utf-8")
    pattern = r'tvg-id="([^"]*)" tvg-logo="([^"]*)" group-title="([^"]*)",(.*)\n(\S+)'
    for ident, logo, sport, name, url in re.findall(pattern, text):
        spanish = ident.endswith(("-es", "-esp"))
        yield channel(
            ident, name, "ES" if ident == "fifa-esp" else "MX" if spanish else "GB" if ident in ("talksport", "realmadrid") else "US",
            "deportes", logo=logo, urls=[url], official=True, sport="" if sport == "general" else sport,
        )


def spain():
    """The open channels of Spain, as TDTChannels keeps them."""
    data = json.loads(get("https://www.tdtchannels.com/lists/tv.json") or b'{"countries":[]}')
    for country in data["countries"]:
        if country["name"] != "Spain":
            continue
        for ambit in country["ambits"]:
            label = ambit["name"]
            for item in ambit["channels"]:
                urls = [
                    o["url"] for o in item["options"]
                    if o["format"] == "m3u8" and allowed(item["name"], o["url"])
                ]
                if urls and label != "Eventuales":
                    yield channel(
                        f"tdt.{item['epg_id'] or key_of(item['name'])}", item["name"], "ES",
                        theme(item["name"], label if label != "Streaming" else ""),
                        logo=item.get("logo") or "", urls=urls, official=True,
                        geo="GEO" in (item.get("extra_info") or []), epg=item.get("epg_id"),
                    )


def world():
    """Open broadcasters from iptv-org's catalogue."""
    load = lambda name: json.loads(get(f"https://iptv-org.github.io/api/{name}.json") or b"[]")
    info = {c["id"]: c for c in load("channels")}
    blocked = {b["channel"] for b in load("blocklist")}
    logos = {}
    for logo in load("logos"):
        logos.setdefault(logo["channel"], logo["url"])
    found = {}
    for stream in load("streams"):
        c = info.get(stream.get("channel"))
        if (
            c is None or c["is_nsfw"] or c["closed"] or c["id"] in blocked
            or stream.get("user_agent") or stream.get("referrer")
            or (c["country"] if c["country"] != "UK" else "GB") not in COUNTRIES
            or "shop" in c["categories"]
            or not allowed(c["name"], stream["url"])
        ):
            continue
        country = "GB" if c["country"] == "UK" else c["country"]
        if c["id"] not in found:
            found[c["id"]] = channel(
                c["id"], c["name"], country,
                theme(c["name"], *(k for k in c["categories"] if k != "animation" or len(c["categories"]) < 3)), logo=logos.get(c["id"], "")
            )
        labels = stream.get("labels") or []
        found[c["id"]]["geo"] |= "Geo-blocked" in labels
        found[c["id"]]["urls"].append(stream["url"])
    return found.values()


SERVICES = [
    ("PlutoTV", "https://jmp2.uk/plu-{}.m3u8", "mx es ar cl us gb br fr it de ca"),
    ("SamsungTVPlus", "https://jmp2.uk/stvp-{}", "mx es us gb br pt fr it de ca"),
]


def services():
    """The free services with ads, country by country. Their channels carry
    their own guide. They are not probed: the address goes through a small
    community redirector that asks not to be hammered."""
    for service, address, regions in SERVICES:
        data = get(f"https://i.mjh.nz/{service}/.channels.json.gz", unzip=True)
        everything = json.loads(data)["regions"] if data else {}
        for region in regions.split():
            for ident, c in everything.get(region, {}).get("channels", {}).items():
                if c.get("license_url") or not c.get("name"):
                    continue  # copy-protected: the app cannot play it
                country, group = region.upper(), c.get("group") or ""
                item = channel(
                    f"{service[:2].lower()}.{region}.{ident}", c["name"], country, theme(c["name"], group),
                    logo=c.get("logo") or "", urls=[address.format(ident)], official=True, trusted=True,
                )
                if country == "US" and re.search(r"espa[nñ]ol|latin|noticias", f"{group} {c['name']}", re.I):
                    item["lang"] = "es"
                    if re.search(r"espa[nñ]ol|latin", group, re.I):
                        item["theme"] = theme(c["name"], "", (c.get("description") or "")[:80])
                programs = [p for p in c.get("programs") or [] if p[1]]
                for (start, title, *_), after in zip(programs, [*programs[1:], None]):
                    stop = after[0] if after else start + 3600
                    item["programs"].append([start // 60, stop // 60, title[:110]])
                yield item


# ── Checking ─────────────────────────────────────────────────────────────
def probe(url):
    """The height of the picture, or 0 when nothing can be seen."""
    try:
        answer = subprocess.run(
            ["ffprobe", "-v", "error", "-user_agent", AGENT, "-rw_timeout", "12000000",
             "-show_entries", "stream=codec_type,height", "-of", "csv=p=0", url],
            capture_output=True, text=True, timeout=22, check=False,
        ).stdout
    except subprocess.TimeoutExpired:
        return 0
    return max([int(h) for h in re.findall(r"video,(\d+)", answer)] or [0])


def check(channels, previous, workers=50):
    """Adds this round to each address's memory: the last sixteen answers."""
    state = {}
    urls = {u for c in channels if not c.get("trusted") for u in c["urls"]}
    with concurrent.futures.ThreadPoolExecutor(workers) as pool:
        first = dict(zip(urls, pool.map(probe, urls)))
        failed = [u for u, height in first.items() if not height]
        first |= {u: h for u, h in zip(failed, pool.map(probe, failed)) if h}
    for url, height in first.items():
        seen, best = previous.get(url, ["", 0])
        state[url] = [(seen + ("1" if height else "0"))[-16:], height or best]
    print(f"{sum(map(bool, first.values()))}/{len(first)} addresses answer")
    return state


def settle(channels, state):
    """Orders each channel's addresses, and drops the ones never seen working."""
    kept = []
    for c in channels:
        if c.get("trusted"):
            c.update(height=720, steady=95)
            kept.append(c)
            continue
        rated = []
        for url in dict.fromkeys(c["urls"]):
            seen, height = state.get(url, ["", 0])
            if "1" in seen[-8:]:
                rated.append((seen.count("1") / len(seen), height, url))
        if not rated and not (c["geo"] and c["official"]):
            continue
        rated.sort(key=lambda r: (round(r[0], 1), min(r[1], 1080)), reverse=True)
        c["urls"] = [r[2] for r in rated][:4] or c["urls"][:2]
        c["height"] = rated[0][1] if rated else 720
        c["steady"] = round(rated[0][0] * 100) if rated else 0
        c["geo"] = not rated
        kept.append(c)
    return kept


def merge(sources):
    """One entry per channel and country; the first source to name it wins and
    the others lend it their addresses."""
    kept = {}
    for item in sources:
        key = (item["country"], key_of(item["name"]))
        if key not in kept:
            kept[key] = item
            continue
        same = kept[key]
        if bool(same.get("trusted")) == bool(item.get("trusted")):
            same["urls"] += item["urls"]
        elif not same.get("trusted"):
            same.setdefault("spare", []).extend(item["urls"])
        same["programs"] = same["programs"] or item["programs"]
        same["logo"] = same["logo"] or item["logo"]
    return list(kept.values())


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("out", type=pathlib.Path)
    parser.add_argument("--previous", type=pathlib.Path)
    parser.add_argument("--no-probe", action="store_true")
    options = parser.parse_args()

    channels = merge([*ours(), *spain(), *world(), *services()])
    count = collections.Counter(c["country"] for c in channels)
    print(len(channels), "candidates", dict(count.most_common()))
    old = options.previous / "estado.json" if options.previous else None
    previous = json.loads(old.read_text()) if old and old.exists() else {}
    if options.no_probe:
        state = {u: previous.get(u, ["1", 720]) for c in channels for u in c["urls"]}
    else:
        state = check(channels, previous)
    channels = settle(channels, state)
    if len(channels) < 1500 and not options.no_probe:
        sys.exit(f"only {len(channels)} channels: keeping the last good list")

    # Guides: our sports pairs, Spain's own, and what the services bring.
    now = int(time.time() // 60)
    until = now + 30 * 60
    sport_guide = sports.build()
    spain_guide = sports.xmltv(get("https://www.tdtchannels.com/epg/TV.xml.gz", unzip=True), now, until)
    guides = collections.defaultdict(dict)
    for c in channels:
        full = sport_guide.get(c["id"]) or spain_guide.get(c.get("epg") or "")
        rows = full or [[start, stop, title, "", ""] for start, stop, title in c["programs"]]
        rows = [r for r in rows if r[1] > now and r[0] < until]
        c["nonstop"] = is_nonstop(c, rows)
        for row in rows:
            row[4] = sports.sport_in(c["theme"], row[2], row[3])
        if c["theme"] == "deportes" and not c["sport"]:
            c["sport"] = sports.sport_of(c["name"], "")
        if rows:
            guides[c["country"]][c["id"]] = rows

    order = {"es": 0, "en": 1}
    channels.sort(key=lambda c: (order.get(c["lang"], 2), c["geo"], -min(c["steady"], 90) // 10, not c["official"], -min(c["height"], 1080)))
    out = options.out
    (out / "guia").mkdir(parents=True, exist_ok=True)
    dump = lambda value: json.dumps(value, ensure_ascii=False, separators=(",", ":"))
    rows = [
        [c["id"], c["name"], c["logo"], c["country"], c["lang"], c["theme"], c["sport"], c["height"],
         c["steady"], int(c["geo"]), [*c["urls"], *c.get("spare", [])][:4], int(c["nonstop"])]
        for c in channels
    ]
    (out / "canales.json").write_text(dump({"at": now, "channels": rows}), encoding="utf-8")
    (out / "estado.json").write_text(dump(state), encoding="utf-8")
    for country, guide in guides.items():
        (out / "guia" / f"{country}.json").write_text(dump({"at": now, "channels": guide}), encoding="utf-8")
    print(len(channels), "channels;", sum(map(len, guides.values())), "with a guide;",
          sum(c["height"] >= 720 for c in channels), "in HD;",
          dict(collections.Counter(c["theme"] for c in channels)))
    print(dict(collections.Counter(c["country"] for c in channels).most_common()))
    print({p.name: p.stat().st_size // 1024 for p in sorted(out.rglob("*.json"))}, "KB")


if __name__ == "__main__":
    main()
