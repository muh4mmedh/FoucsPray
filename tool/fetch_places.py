#!/usr/bin/env python3
"""Build assets/places_<cc>.json from OpenStreetMap places of worship.

    python tool/fetch_places.py LK                   query Overpass
    python tool/fetch_places.py LK --from reply.json  read a saved reply
    python tool/fetch_places.py --check              self-test

Map data (c) OpenStreetMap contributors, ODbL.
"""
import argparse
import datetime
import json
import math
import pathlib
import urllib.parse
import urllib.request

OVERPASS = "https://overpass-api.de/api/interpreter"
RELIGIONS = {
    "muslim": "muslim",
    "islamic": "muslim",
    "christian": "christian",
    "buddhist": "buddhist",
    "hindu": "hindu",
}


def fetch(country):
    query = (
        '[out:json][timeout:300];'
        f'area["ISO3166-1"="{country}"][admin_level=2]->.a;'
        'nwr["amenity"="place_of_worship"](area.a);'
        'out tags bb;'
    )
    request = urllib.request.Request(
        OVERPASS,
        data=urllib.parse.urlencode({"data": query}).encode(),
        headers={"User-Agent": "generic-client/1.0"},
    )
    with urllib.request.urlopen(request, timeout=330) as reply:
        data = json.load(reply)
    # Overpass reports a timeout or memory limit as a remark beside a partial list.
    if "remark" in data:
        raise SystemExit(f"Overpass: {data['remark']}")
    return data


def radius_for(south, west, north, east):
    """Half the bounding box diagonal plus 50 m, kept between 100 and 400."""
    height = (north - south) * 111_320
    width = (east - west) * 111_320 * math.cos(math.radians((north + south) / 2))
    return max(100, min(400, round(math.hypot(height, width) / 2 + 50)))


def convert(reply):
    places = []
    for element in reply["elements"]:
        tags = element.get("tags", {})
        religion = RELIGIONS.get(tags.get("religion"))
        if religion is None:
            continue
        box = element.get("bounds")
        if box:
            south, west = box["minlat"], box["minlon"]
            north, east = box["maxlat"], box["maxlon"]
        elif "lat" in element:
            south = north = element["lat"]
            west = east = element["lon"]
        else:
            continue
        name = tags.get("name:en") or tags.get("name") or ""
        places.append([
            element["type"][0] + str(element["id"]),
            religion,
            name.strip(),
            round((south + north) / 2, 5),
            round((west + east) / 2, 5),
            radius_for(south, west, north, east),
        ])
    return places


def check():
    def node(i, **tags):
        return {"type": "node", "id": i, "lat": 6.9, "lon": 79.85, "tags": tags}

    big_way = {
        "type": "way",
        "id": 2,
        "bounds": {"minlat": 6.9, "minlon": 79.8, "maxlat": 6.91, "maxlon": 79.81},
        "tags": {"religion": "islamic", "name": "Local", "name:en": "English"},
    }
    places = convert({"elements": [
        node(1, religion="buddhist", name="Vihara"),
        big_way,
        node(3, religion="jain", name="Dropped"),
        node(4, religion="hindu"),
        node(5),
    ]})
    assert [p[0] for p in places] == ["n1", "w2", "n4"], places
    assert places[0] == ["n1", "buddhist", "Vihara", 6.9, 79.85, 100]
    assert places[1] == ["w2", "muslim", "English", 6.905, 79.805, 400]
    assert places[2][2] == ""
    print("check passed")


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("country", nargs="?", help="ISO 3166-1 code, for example LK")
    parser.add_argument("--from", dest="source", help="saved Overpass reply")
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    if args.check:
        check()
        return
    if not args.country or not args.country.isalpha() or len(args.country) != 2:
        parser.error("give a two-letter country code")
    country = args.country.upper()

    if args.source:
        with open(args.source, encoding="utf-8") as file:
            reply = json.load(file)
    else:
        reply = fetch(country)
    places = convert(reply)
    if not places:
        raise SystemExit("no places found; asset left unchanged")

    target = pathlib.Path(__file__).resolve().parent.parent / "assets" / f"places_{country.lower()}.json"
    target.parent.mkdir(exist_ok=True)
    body = json.dumps(
        {"country": country, "generated": datetime.date.today().isoformat(), "places": places},
        ensure_ascii=False,
        separators=(",", ":"),
    )
    target.write_text(body, encoding="utf-8")
    counts = {}
    for place in places:
        counts[place[1]] = counts.get(place[1], 0) + 1
    print(f"{target}: {len(places)} places, {target.stat().st_size} bytes, {counts}")


if __name__ == "__main__":
    main()
