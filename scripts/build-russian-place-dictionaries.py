"""Extract names for the Russian spell checker from public geographic data."""

import argparse
import json
import re
import xml.etree.ElementTree as ET
from pathlib import Path
from zipfile import ZipFile


DICTIONARIES = Path(__file__).resolve().parents[1] / "vscode-extension" / "typemate-vscode" / "dictionaries"
SPREADSHEET_NS = "{http://schemas.openxmlformats.org/spreadsheetml/2006/main}"
NAME_WORD = re.compile(r"(?<![\w-])[А-ЯЁа-яё]{2,32}(?:-[А-ЯЁа-яё]{1,32})*(?![\w-])")
NAME_CASE = re.compile(r"^(?:[А-ЯЁ]?[а-яё]+)(?:-[А-ЯЁ]?[а-яё]*)*$")
OSM_NAME_TAGS = ("name:ru", "alt_name:ru", "old_name:ru", "short_name:ru", "brand:ru", "name", "old_name")
GEONAMES_COUNTRIES = {
    "KZ": ("kazakhstan", "terrain and water features in Kazakhstan", ("H", "T")),
    "KG": ("kyrgyzstan", "geographic names in Kyrgyzstan", ("A", "P", "H", "T")),
    "UZ": ("uzbekistan", "geographic names in Uzbekistan", ("A", "P", "H", "T")),
}


def write_dictionary(filename, sources, names):
    words = set()
    for name in names:
        normalized = name.replace("‐", "-").replace("‑", "-")
        for word in NAME_WORD.findall(normalized):
            if len(word) >= 3 and word[0].isupper() and NAME_CASE.fullmatch(word):
                words.add(word)
    if not words:
        raise ValueError(f"No Russian name entries for {filename}")
    header = "".join(f"# {source}\n" for source in sources)
    output = DICTIONARIES / filename
    output.write_text(header + "\n".join(sorted(words)) + "\n", encoding="utf-8", newline="\n")
    print(f"{filename}: {len(words)} distinct name tokens")


def kato_names(filename):
    ns = SPREADSHEET_NS
    with ZipFile(filename) as data:
        items = ET.fromstring(data.read("xl/sharedStrings.xml"))
        strings = ["".join(part.text or "" for part in item.iter(ns + "t")) for item in items]
        sheet = ET.fromstring(data.read("xl/worksheets/sheet1.xml"))
    rows = sheet.iter(ns + "row")
    header = next(rows)
    russian_columns = [
        re.match(r"[A-Z]+", cell.attrib["r"]).group()
        for cell in header
        if cell.get("t") == "s" and strings[int(cell.findtext(ns + "v"))] == "rus_name"
    ]
    if len(russian_columns) != 1:
        raise ValueError("KATO sheet must have one rus_name column")
    russian_cell = re.compile(russian_columns[0] + r"\d+")
    for row in rows:
        for cell in row:
            if russian_cell.fullmatch(cell.attrib["r"]) and cell.get("t") == "s":
                yield strings[int(cell.findtext(ns + "v"))]


def geonames_feature_names(country_file, alternates_file, country_code, feature_classes):
    ids = set()
    entry = f"{country_code}.txt"
    with ZipFile(country_file) as data:
        for row in data.read(entry).decode("utf-8").splitlines():
            fields = row.split("\t")
            if fields[6] in feature_classes:
                ids.add(fields[0])
                yield fields[1]
    with ZipFile(alternates_file) as data:
        for row in data.read(entry).decode("utf-8").splitlines():
            _, feature_id, language, name, *_ = row.split("\t")
            if feature_id in ids and language == "ru":
                yield name


def write_geonames_dictionary(country_code, country_file, alternates_file):
    stem, description, feature_classes = GEONAMES_COUNTRIES[country_code]
    write_dictionary(f"{stem}-geonames-names.txt", [
        f"Derived from GeoNames {description}.",
        "https://www.geonames.org/ — https://creativecommons.org/licenses/by/4.0/",
    ], geonames_feature_names(country_file, alternates_file, country_code, feature_classes))


def osm_names(files):
    for filename in files:
        data = json.loads(filename.read_bytes())
        if data.get("remark") or not data["elements"]:
            raise ValueError(f"Incomplete OpenStreetMap extract: {filename}")
        for element in data["elements"]:
            tags = element.get("tags", {})
            if tags.get("access") == "private" and "highway" not in tags:
                continue
            for key in OSM_NAME_TAGS:
                if tags.get(key):
                    yield tags[key]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--geonames-country", choices=GEONAMES_COUNTRIES,
                        help="Build one GeoNames list from its country and alternate-name ZIPs")
    parser.add_argument("sources", type=Path, nargs="+",
                        help="KATO workbook, GeoNames ZIPs and Almaty Overpass JSONs, or two country ZIPs")
    args = parser.parse_args()
    if args.geonames_country:
        if len(args.sources) != 2:
            parser.error("--geonames-country requires the country ZIP and the alternate-name ZIP")
        write_geonames_dictionary(args.geonames_country, *args.sources)
        return

    if len(args.sources) < 4:
        parser.error("Provide a KATO workbook, two GeoNames ZIPs and at least one Almaty Overpass JSON")
    kato, geonames, geonames_alternates, *osm = args.sources
    write_dictionary("kazakhstan-kato-names.txt", [
        "Bureau of National Statistics of the Republic of Kazakhstan, KATO.",
        "https://stat.gov.kz/ru/classifiers/statistical/21/#classifiers-199",
        "https://stat.gov.kz/ru/description/",
    ], kato_names(kato))
    write_geonames_dictionary("KZ", geonames, geonames_alternates)
    write_dictionary("almaty-osm-names.txt", [
        "Derived from OpenStreetMap contributors, Almaty and surrounding area.",
        "https://www.openstreetmap.org/copyright — https://opendatacommons.org/licenses/odbl/1-0/",
    ], osm_names(osm))


if __name__ == "__main__":
    main()
