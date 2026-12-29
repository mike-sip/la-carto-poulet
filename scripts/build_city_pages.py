#!/usr/bin/env python3
"""Writes docs/poulet/: one static page per city with enough chicken places, an index, and docs/sitemap.xml.

    python3 scripts/build_city_pages.py              # reads the public API, no secret needed
    python3 scripts/build_city_pages.py --self-test

Run it after the monthly import, then merge the result: GitHub Pages serves docs/ from main.
"""
from __future__ import annotations

import json
import re
import subprocess
import sys
from collections import Counter, defaultdict
from datetime import date
from html import escape
from pathlib import Path

from import_osm import TIMEZONES, normalize

DOCS = Path(__file__).resolve().parent.parent / "docs"
SITE = "https://mike-sip.github.io/la-carto-poulet"
STORE = "https://apps.apple.com/fr/app/id6826685589"
# The publishable key is public by design: it ships in the app and in docs/conclave.html.
API = "https://tnkkgcyeokiuxjtrnyfr.supabase.co"
KEY = "sb_publishable__Z30VZUIiotfcbCsg5vmaA_sOYqKITe"
PAGE = 1000  # the API's maximum number of rows per answer
MIN_PLACES = 5  # below, a page says too little to be worth a visit
MIN_TOTAL = 1000  # the base holds about 1,850 places: far fewer means something broke

TERRITORIES = {"GP": "Guadeloupe", "MQ": "Martinique", "GF": "Guyane", "RE": "La Réunion", "YT": "Mayotte",
               "MF": "Saint-Martin", "BL": "Saint-Barthélemy", "PM": "Saint-Pierre-et-Miquelon",
               "PF": "Polynésie française", "NC": "Nouvelle-Calédonie", "WF": "Wallis-et-Futuna"}
TERRITORY_OF = {zone: TERRITORIES[code] for code, zone in TIMEZONES.items()}

STYLE = """
  body { margin: 0; font: 18px/1.5 system-ui, sans-serif; background: #fff; color: #14213d; }
  header { background: #ffc83d; padding: 32px 24px; }
  header > *, main, footer { max-width: 720px; margin: 0 auto; }
  main, footer { padding: 16px 24px; }
  h1 { margin: 8px auto; line-height: 1.2; }
  a { color: #2448c9; }
  .store { display: inline-block; padding: 14px 24px; border-radius: 12px; font-weight: 600; text-decoration: none; background: #b3261e; color: #fff; }
  ul { list-style: none; padding: 0; }
  li { padding: 12px 0; border-top: 1px solid #5a647766; overflow-wrap: anywhere; }
  li a { display: inline-block; padding: 8px 16px 8px 0; }
  li p { margin: 0; }
  footer { color: #5a6477; font-size: 15px; }
  a:focus-visible { outline: 3px solid #2448c9; outline-offset: 3px; }
"""


def slug(text: str) -> str:
    """"Saint-Étienne" -> "saint-etienne"."""
    return re.sub(r"[^a-z0-9]+", "-", normalize(text)).strip("-")


def at(city: str) -> str:
    """"à Lyon", "au Mans", "aux Abymes"."""
    if city.startswith("Le "):
        return f"au {city[3:]}"
    if city.startswith("Les "):
        return f"aux {city[4:]}"
    return f"à {city}"


def cities(places: list[dict]) -> dict[str, tuple[str, list[dict]]]:
    """slug -> (city, places), the biggest first. Overseas cities carry their territory: there are two Saint-Denis."""
    groups = defaultdict(list)
    for place in places:
        if place["city"]:
            groups[place["city"], TERRITORY_OF.get(place["timezone"])].append(place)
    found = {}
    for (city, territory), members in sorted(groups.items(), key=lambda g: (-len(g[1]), g[0][0])):
        if len(members) >= MIN_PLACES:
            name = f"{city} ({territory})" if territory else city
            assert slug(name) not in found, name  # two cities on one page address
            found[slug(name)] = (name, sorted(members, key=lambda p: normalize(p["name"])))
    return found


def page(title: str, description: str, path: str, heading: str, intro: str, body: str, today: date) -> str:
    return f"""<!DOCTYPE html>
<html lang="fr">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{escape(title)}</title>
<meta name="description" content="{escape(description)}">
<meta property="og:title" content="{escape(title)}">
<meta property="og:description" content="{escape(description)}">
<link rel="canonical" href="{SITE}/{path}">
<style>{STYLE}</style>
</head>
<body>
<header>
<h1>{escape(heading)}</h1>
<p>{escape(intro)}</p>
<p><a class="store" href="{STORE}">Voir la carte dans l'app iPhone</a></p>
</header>
<main>
{body}
</main>
<footer>
<p>Données © les contributeurs d'<a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a>, licence ODbL, relevées le {today:%d/%m/%Y}. Elles peuvent avoir changé : vérifie avant de te déplacer.</p>
<p><a href="{SITE}/">La Carto'Poulet</a></p>
</footer>
</body>
</html>
"""


def place_item(place: dict) -> str:
    facts = [place["address"], "À emporter" if place["takeaway"] else None,
             {"only": "100 % halal", "yes": "Propose du halal"}.get(place["halal"])]
    details = ". ".join(escape(fact) for fact in facts if fact)
    return (f'<li><strong>{escape(place["name"])}</strong>' + (f"<p>{details}</p>" if details else "<br>") +
            f'<a href="https://maps.apple.com/?daddr={place["lat"]},{place["lng"]}">Itinéraire</a>'
            f'<a href="../resto?id={int(place["id"])}">Ouvrir dans l\'app</a></li>')


def city_page(key: str, city: str, places: list[dict], today: date) -> str:
    halal, takeaway = sum(bool(p["halal"]) for p in places), sum(bool(p["takeaway"]) for p in places)
    known = [text for count, text in ((halal, f"{halal} avec du halal"), (takeaway, f"{takeaway} à emporter")) if count]
    intro = f"{len(places)} restos spécialisés dans le poulet" + (f", dont au moins {' et '.join(known)}" if known else "") + "."
    body = ""
    for kind, heading in (("fast_food", "Fast foods"), ("restaurant", "Restaurants")):
        items = [place_item(p) for p in places if p["kind"] == kind]
        if items:
            body += f"<h2>{heading}</h2>\n<ul>\n" + "\n".join(items) + "\n</ul>\n"
    body += '<p><a href="./">Toutes les villes</a></p>'
    return page(f"Poulet {at(city)} : {len(places)} restos – La Carto'Poulet", f"Où manger du poulet {at(city)} ? {intro}",
                f"poulet/{key}", f"Où manger du poulet {at(city)} ?", intro, body, today)


def build(places: list[dict], today: date) -> dict[str, str]:
    """File path under docs/ -> content."""
    found = cities(places)
    files = {f"poulet/{key}.html": city_page(key, city, members, today) for key, (city, members) in found.items()}
    rows = "\n".join(f'<li><a href="{key}">{escape(city)}</a> {len(members)} restos</li>' for key, (city, members) in found.items())
    files["poulet/index.html"] = page(
        "Où manger du poulet en France ? – La Carto'Poulet", f"Les restos poulet de {len(found)} villes de France, outre-mer compris.",
        "poulet/", "Où manger du poulet en France ?", f"{len(found)} villes où le poulet ne manque pas.", f"<ul>\n{rows}\n</ul>", today)
    urls = [f"{SITE}/", f"{SITE}/poulet/"] + [f"{SITE}/poulet/{key}" for key in found]
    files["sitemap.xml"] = ('<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n' +
                            "".join(f"<url><loc>{url}</loc></url>\n" for url in urls) + "</urlset>\n")
    return files


def fetch() -> list[dict]:
    places = []
    while True:
        # curl, like import_osm: the system Python's TLS is too old.
        answer = subprocess.run(
            ["curl", "-sS", "--fail", "-m", "60", "-H", f"apikey: {KEY}",
             f"{API}/rest/v1/restaurant_info?select=id,name,kind,address,city,lat,lng,timezone,takeaway,halal"
             f"&order=id&limit={PAGE}&offset={len(places)}"], capture_output=True, check=True)
        rows = json.loads(answer.stdout)
        places += rows
        if len(rows) < PAGE:
            return places


def self_test() -> None:
    def place(id: int, city: str | None = "Lyon", **more) -> dict:
        return {"id": id, "name": f"Poulet {id}", "kind": "fast_food", "address": None, "city": city, "lat": 45.7, "lng": 4.8,
                "timezone": "Europe/Paris", "takeaway": None, "halal": None, **more}
    assert slug("Saint-Étienne") == "saint-etienne" and slug("L'Haÿ-les-Roses") == "l-hay-les-roses"
    assert [at(c) for c in ("Lyon", "Le Mans", "Les Abymes", "La Rochelle", "Lens")] == [
        "à Lyon", "au Mans", "aux Abymes", "à La Rochelle", "à Lens"]
    places = ([place(i) for i in range(4)] + [place(4, name="<script>&", kind="restaurant", halal="only", takeaway=True)]
              + [place(i, "Saint-Denis") for i in range(10, 15)]
              + [place(i, "Saint-Denis", timezone="Indian/Reunion") for i in range(20, 26)]
              + [place(i, "Petiteville") for i in range(30, 34)] + [place(i, None) for i in range(40, 50)])
    files = build(places, date(2026, 12, 29))
    assert set(files) == {"poulet/index.html", "poulet/lyon.html", "poulet/saint-denis.html",
                          "poulet/saint-denis-la-reunion.html", "sitemap.xml"}, files.keys()
    lyon = files["poulet/lyon.html"]
    assert "&lt;script&gt;&amp;" in lyon and "<script>" not in lyon  # names come from OpenStreetMap: anyone can edit them
    assert "5 restos spécialisés dans le poulet, dont au moins 1 avec du halal et 1 à emporter." in lyon
    assert "OpenStreetMap" in lyon and "29/12/2026" in lyon and lyon.count("<li>") == 5
    assert Counter(files["sitemap.xml"].split("\n"))[f"<url><loc>{SITE}/poulet/lyon</loc></url>"] == 1
    print(f"self-test ok ({len(files)} files)")


def main() -> None:
    if "--self-test" in sys.argv:
        return self_test()
    places = fetch()
    if len(places) < MIN_TOTAL:
        raise SystemExit(f"Only {len(places)} places: nothing was written.")
    files = build(places, date.today())
    folder = DOCS / "poulet"
    folder.mkdir(exist_ok=True)
    for old in folder.glob("*.html"):  # cities that fell below the limit
        old.unlink()
    for path, content in files.items():
        (DOCS / path).write_text(content)
    print(f"{len(files) - 2} cities from {len(places)} places")


if __name__ == "__main__":
    main()
