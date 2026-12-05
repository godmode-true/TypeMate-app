"""Refresh the offline brand suggestions from public Unicode labels and local curation."""

import hashlib
import json
import re
import unicodedata
from dataclasses import dataclass, field
from pathlib import Path
from urllib.parse import urlencode
from urllib.request import Request, urlopen


ROOT = Path(__file__).resolve().parent.parent
NSI_VERSION = "9.0.20261121"
NSI_URL = f"https://cdn.jsdelivr.net/npm/name-suggestion-index@{NSI_VERSION}/dist/json/nsi.min.json"
NSI_SHA256 = "3ee52cb76f1058cd47198310f098bc20c08af1ca765d1de599d0da0139235c32"
WIKIDATA_ENDPOINT = "https://qlever.dev/api/wikidata"
REGIONAL_ISO = frozenset("am az by ge kg kz md ru tj tm ua uz".split())
REGIONAL_QIDS = "Q399 Q227 Q184 Q230 Q813 Q232 Q217 Q159 Q863 Q874 Q212 Q265"
COMPANY_CLASSES = (
    "Q4830453 Q783794 Q891723 Q22687 Q786820 Q507619 Q1331793 Q6881511 Q658255 "
    "Q1631129 Q46970 Q1058914 Q161726 Q21980538 Q567521 Q650241 Q167037 Q5225895 Q270791"
)
EXCLUDED_NSI_CATEGORIES = {
    "brands/office/association", "brands/office/government", "brands/office/union",
    "brands/office/political_party", "brands/amenity/place_of_worship",
}
TRIM_QUALIFIER = re.compile(
    r"\s+\((?:компания|бренд|торговая марка|сеть магазинов|авиакомпания|банк|"
    r"платёжная система|напиток|программа|company|brand|retailer|airline|bank|software|drink)\)$",
    re.IGNORECASE,
)
TYPOGRAPHY = str.maketrans({"’": "'", "‘": "'", "–": "-", "—": "-", "‑": "-"})


def download(url, accept="application/json"):
    request = Request(url, headers={"Accept": accept, "User-Agent": "TypeMateBrandDictionary/1.0"})
    with urlopen(request, timeout=60) as response:
        return response.read()


def clean_label(value):
    if not isinstance(value, str):
        return ""
    value = " ".join(unicodedata.normalize("NFC", value).split())
    if len(value) > 90 or not value or any(ch in value for ch in "<>{}|\ufffd"):
        return ""
    if re.match(r"^(?:https?://|www\.)", value, re.IGNORECASE):
        return ""
    letters = [ch for ch in value if ch.isalpha()]
    if not letters or not all(
        unicodedata.name(ch, "").startswith(("LATIN ", "CYRILLIC ")) for ch in letters
    ):
        return ""
    return value


def name_key(value):
    return unicodedata.normalize("NFKC", value).translate(TYPOGRAPHY).casefold()


def unique_labels(values):
    result = {}
    for value in values:
        label = clean_label(value)
        if label:
            result.setdefault(name_key(label), label)
    return result


@dataclass
class Brand:
    priority: int
    names: dict[str, str]
    aliases: dict[str, str] = field(default_factory=dict)

    def entry(self):
        names = list(self.names.values())
        aliases = [value for key, value in self.aliases.items() if key not in self.names]
        return [self.priority, names, aliases] if aliases else [self.priority, names]


class BrandCatalog:
    def __init__(self):
        self.brands = []
        self.by_name = {}
        self.by_qid = {}

    def add(self, names, aliases, priority, qid=""):
        names = unique_labels(names)
        if not names:
            return
        brand = self.by_qid.get(qid) or next(
            (self.by_name[key] for key in names if key in self.by_name), None
        )
        if brand is None:
            brand = Brand(priority, {})
            self.brands.append(brand)
        aliases = unique_labels(aliases)
        for key, value in names.items():
            owner = self.by_name.setdefault(key, brand)
            if owner is not brand:
                continue
            if brand.priority > 0 or priority == 0 or not brand.names:
                brand.names.setdefault(key, value)
            else:
                aliases.setdefault(key, value)
        brand.priority = min(brand.priority, priority)
        for key, value in aliases.items():
            brand.aliases.setdefault(key, value)
        if qid:
            self.by_qid.setdefault(qid, brand)


def read_curated(catalog):
    source = Path(__file__).with_name("hotstring-brand-names-curated.txt")
    for line in source.read_text(encoding="utf-8").splitlines():
        if not line.strip() or line.startswith("#"):
            continue
        names, _, aliases = line.partition(" / ")
        catalog.add(names.split("|"), aliases.split("|"), 0)


def read_nsi(catalog):
    raw = download(NSI_URL)
    if hashlib.sha256(raw).hexdigest() != NSI_SHA256:
        raise ValueError("Name Suggestion Index download does not match the pinned snapshot")
    data = json.loads(raw)
    for category, collection in sorted(data["nsi"].items()):
        if not category.startswith("brands/") or category in EXCLUDED_NSI_CATEGORIES:
            continue
        for item in collection["items"]:
            tags = item["tags"]
            brand = tags.get("brand")
            if not brand:
                continue
            locations = {
                position.split("-", 1)[0]
                for position in item.get("locationSet", {}).get("include", [])
                if isinstance(position, str)
            }
            priority = 9 if locations & REGIONAL_ISO else 15 if "001" in locations or len(locations) >= 3 else 30
            localized = [
                tags.get("brand:ru") or tags.get("name:ru"),
                tags.get("brand:en") or tags.get("name:en"),
            ]
            catalog.add([brand, *localized], item.get("matchNames", []), priority, tags.get("brand:wikidata", ""))


def query_wikidata(classes, minimum_links, regional):
    class_values = " ".join("wd:" + qid for qid in classes.split())
    country_values = " ".join("wd:" + qid for qid in REGIONAL_QIDS.split())
    geography = f"VALUES ?country {{ {country_values} }} ?item wdt:P17 ?country ." if regional else ""
    query = f"""
PREFIX wd: <http://www.wikidata.org/entity/>
PREFIX wdt: <http://www.wikidata.org/prop/direct/>
PREFIX wikibase: <http://wikiba.se/ontology#>
PREFIX rdfs: <http://www.w3.org/2000/01/rdf-schema#>
SELECT DISTINCT ?item ?links ?ru ?en ?mul WHERE {{
    VALUES ?class {{ {class_values} }}
    ?item wdt:P31 ?class ; wikibase:sitelinks ?links .
    {geography}
    FILTER(?links >= {minimum_links})
    MINUS {{ ?item wdt:P576 ?dissolved }}
    OPTIONAL {{ ?item rdfs:label ?ru . FILTER(LANG(?ru) = "ru") }}
    OPTIONAL {{ ?item rdfs:label ?en . FILTER(LANG(?en) = "en") }}
    OPTIONAL {{ ?item rdfs:label ?mul . FILTER(LANG(?mul) = "mul") }}
    FILTER(BOUND(?ru) || BOUND(?en) || BOUND(?mul))
}}
ORDER BY ?item
"""
    url = WIKIDATA_ENDPOINT + "?" + urlencode({"query": query})
    raw = download(url, "application/sparql-results+json")
    return json.loads(raw)["results"]["bindings"]


def read_wikidata(catalog):
    counts = {}
    for scope, classes, minimum_links, regional in (
        ("regional", COMPANY_CLASSES + " Q431289", 1, True),
        ("world", COMPANY_CLASSES + " Q431289", 10, False),
        ("products", "Q2424752 Q7397", 18, False),
    ):
        rows = query_wikidata(classes, minimum_links, regional)
        counts[scope] = len(rows)
        for row in rows:
            qid = row["item"]["value"].rsplit("/", 1)[-1]
            links = int(row["links"]["value"])
            names = [TRIM_QUALIFIER.sub("", row.get(lang, {}).get("value", "")) for lang in ("ru", "mul", "en")]
            if regional:
                priority = 5 if links >= 10 else 12
            else:
                priority = 10 if links >= 25 else 21
            catalog.add(names, [], priority, qid)
    return counts


def write_catalog(catalog):
    target = ROOT / "resources" / "hotstring-brand-names.json"
    brands = sorted(catalog.brands, key=lambda item: (item.priority, next(iter(item.names))))
    # Keep records on separate lines so refreshing the snapshot produces a readable diff.
    rows = ",\n".join(json.dumps(brand.entry(), ensure_ascii=False, separators=(",", ":")) for brand in brands)
    target.write_text('{"type":"hotstring-brand-names","entries":[\n' + rows + "\n]}\n", encoding="utf-8", newline="\n")


def main():
    catalog = BrandCatalog()
    read_curated(catalog)
    curated_count = len(catalog.brands)
    read_nsi(catalog)
    nsi_count = len(catalog.brands) - curated_count
    wikidata_counts = read_wikidata(catalog)
    write_catalog(catalog)
    print(f"Brands: {len(catalog.brands):,} ({curated_count:,} curated, {nsi_count:,} added from NSI)")
    print(f"Wikidata rows: {wikidata_counts}")


if __name__ == "__main__":
    main()
