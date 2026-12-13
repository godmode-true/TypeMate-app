# Russian spelling dictionary

TypeMate checks Russian spelling locally. It uses RusSpell, CSpell, a curated
interview vocabulary, and Russian names from publicly available sources.

## Participant given names

The given-names.txt file supplies the same offline reference list to the name
fields and the transcript's speaker-label check. It contains first names and
published spelling variants. The local participant dictionary has priority in
suggestions.

- Kazakhstan Bureau of National Statistics, 2021 census. Sheets 1.1, 3.1, 3.2
  and 5.1 supply the published Kazakh, Russian and Uzbek given-name forms,
  including rare rows. [Tables](https://stat.gov.kz/ru/national/2021/) · [Use of data](https://stat.gov.kz/ru/description/)
- The Tajik national names register contributes native spellings from the
  published 2026 list. [Register](https://mmih.tj/SEARCH/DocumentView?DocumentId=127613) · [Text index](https://tajnews.org/imena.html)
- Russia's EGR ZAGS contributes registered spellings from its public rare-name
  samples. [Registry](https://zags.nalog.gov.ru/analytics/names/) · [Archive and methodology](https://podborimeni.ru/kak-schitaem)
  The [НЭН — сервис «Имена»](https://n-e-n.ru/imena/) dataset contributes its
  first-name field only. It is adapted under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).
- Civil registration statistics add forms published in
  [Kyrgyzstan (girls)](https://data.gov.kg/dataset/tott-10-nonyjirphbix-nmeh-debohek),
  [Kyrgyzstan (boys)](https://data.gov.kg/dataset/tott-10-nonyjirphbix-nmeh-majibhnkob)
  (Kyzmat, CC BY), [Uzbekistan](https://kun.uz/90976304),
  [Azerbaijan](https://stat.gov.az/menu/6/statistical_yearbooks/source/WM_2026.pdf#page=24),
  [Moldova](https://www.asp.gov.md/ro/date-deschise/date-statistice/noi-nascuti),
  [Ukraine](https://pzmrujust.gov.ua/novyny/5737-pershyi-dokument-u-zhytti-iaki-imena-otrymaly-25-tysiach-novonarodzhenykh-u-2025-rotsi)
  and [Belarus](https://www.gs.by/2026/01/23/v-belarusi-nazvany-samye-populyarnye-i-redkie-detskie-imena-2025-goda-po-oblastyam/).
- Onomastic references supply attested forms in
  [Turkmen](https://dergipark.org.tr/en/download/article-file/1567064),
  [Kyrgyz](https://termin.mamtil.gov.kg/files/13_file.pdf#page=24) and
  [North Caucasian](https://aheku.net/f1jok/files/3746/kavkaz_imena_new_0.pdf#page=99)
  languages. The sources contribute name spellings only.
- Wikidata contributes native name statements (P1705) from items classified as
  given names (P31), and existing Russian labels where available. It supplements
  the registry sources with Armenian, Georgian, Belarusian, Ukrainian, Romanian,
  Tatar and Bashkir forms, among others. [CC0 data](https://www.wikidata.org/wiki/Wikidata:Licensing)
- US Social Security Administration national counts contribute foreign names
  with at least 250 total registrations in the five annual snapshots of 1985,
  1995, 2005, 2015 and 2024. [SSA data](https://www.ssa.gov/oact/babynames/limits.html)

The initial sources were retrieved on 11 December 2026. The pipeline normalizes Unicode
and hyphens, filters metadata and mixed-script entries, collapses case and
е/ё duplicates, and orders the result by the strongest available frequency
signal. Only name spellings ship. Coverage follows the published sources.
A missing entry means that the spelling deserves review.

Additional registered spellings were checked on 13 December 2026 against
[Astana](https://www.gov.kz/org/astana/press/news/details/89124?lang=ru),
[Kazakhstan](https://www.inform.kz/ru/otzevsa-dosiori-nazvani-samie-neobichnie-imena-novorozhdennih-vkazahstane-425b7723),
[Shymkent](https://kaz.inform.kz/news/2025-zhili-shimkenttkter-balalarina-kanday-erekshe-esm-koydi-f11a5e/),
[Kyrgyzstan](https://ru.archive.kabar.kg/news/maksemus-dobrynia-i-marsiana-nuri-samye-neobychnye-imena-kotorymi-kyrgyzstantcy-nazvali-svoikh-detei/),
[Yakutia](https://ysia.ru/nazvany-populyarnye-i-redkie-imena-novorozhdennyh-v-yakutii-s-nachala-goda/),
[Arkhangelsk](https://arh.mk.ru/social/2024/01/19/arkhangelskiy-zags-prodolzhaet-znakomit-zhiteley-pomorya-s-redkimi-imenami-proshlogo-veka.html) and
[Moscow](https://mel.fm/amp/novosti/2613504-nektariya-apreliya-blagodariya-rossiyana-i-semislav-nazvany-samyye-neobychnyye-imena-novorozhdennykh).
These supplemental names are appended after the ranked entries. They
support exact speaker labels and lookup without changing the priority of
personal names or moving rare variants ahead of existing prefix matches.

## English keyboard correction vocabulary

`en-layout-wordfreq.txt` is a subset of the English large word list in
[wordfreq 3.1.1](https://github.com/rspeer/wordfreq), by Robyn Speer. The data
is adapted and distributed under CC BY-SA 4.0. See `LICENSE.Wordfreq-data.txt`.
The source includes the [Google Books Ngram data](https://books.google.com/ngrams),
[OpenSubtitles](https://www.opensubtitles.org/) and freely available SUBTLEX data
by Marc Brysbaert and colleagues. The [upstream notice](https://github.com/rspeer/wordfreq/blob/master/NOTICE.md)
lists the other contributors and data sources.

To regenerate the list, iterate `wordfreq.iter_wordlist("en", wordlist="large")`
from version 3.1.1 in descending frequency order down to a Zipf score of 3.0.
Keep lowercase ASCII words of 6–32 letters at that threshold, five-letter
words from 3.5 and four-letter words from 4.2. Deduplicate, sort and write one
word per line. Only the generated data ships in TypeMate.

`en-layout-terms.txt` adds public product, service, company and place names
alongside interview and research terminology. It includes the Kazakhstan retail
and financial sectors, Almaty shops, venues and local food and drink brands,
with further coverage for Kyrgyzstan, Uzbekistan and neighbouring markets.
Reference sources include the [Kazakhstan retail association](https://stsrk.kz/?page_id=85),
[Kazakhstan export catalogue](https://www.gov.kz/api/v1/public/assets/2023/2/2/dfa02e6167a0995ff7e6700b3472ca83_original.62832469.pdf),
[National Bank of Kazakhstan register](https://nationalbank.kz/en/news/sistemy-elektronnyh-deneg-kazahstana/18910),
[Esentai Mall](https://www.esentai.com/), [Almaty Mall](https://almatymall.kz/stores/),
[Air Astana](https://ir.airastana.com/en/about-us/), [MBANK](https://mbank.kg/en/about),
[ELCART](https://elcart.kg/), [Uzum](https://uzum.com/en/) and [Korzinka](https://www.korzinka.uz/en).
Global coverage includes food and drink, household and personal care, health,
technology, fashion, finance, transport and travel. Reference portfolios
include [PepsiCo](https://www.pepsico.com/our-brands),
[Coca-Cola](https://www.coca-colacompany.com/brands), [Nestlé](https://www.nestle.com/brands),
[P&G](https://us.pg.com/brands/), [L'Oréal](https://www.loreal.com/en/our-global-brands-portfolio/)
and [Stellantis](https://www.stellantis.com/en/brands).

`en-layout-geonames.txt` adapts the ASCII names in the
[GeoNames KZ, KG and UZ country exports](https://download.geonames.org/export/dump/)
as of 4 December 2026. © GeoNames, [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).
The list selects administrative areas at levels 1 and 2, regional capitals
and settlements of at least 1,000 residents. It normalizes case, removes
administrative suffixes and deduplicates usable names and long name components.
Keyboard correction also recognizes eligible title words from the active
hotstring catalog. The Russian dictionaries and user-protected terms still
take precedence for in-language words. Recognized keyboard sequences retain
their typed case.

The two-way layout correction also uses common letter pairs and triples from
`en-layout-wordfreq.txt` and the bundled OpenCorpora word forms. The table
includes word starts and endings. This lets the editor recognize a plausible
word outside its vocabulary when the typed sequence is clearly unusual.
Regenerate `layout-language-model.json` with `node scripts/build-layout-language-model.mjs`.

## Russian word forms

`ru_RU-russpell.bin` indexes the word forms from
[RusSpell 1.0.9](https://github.com/Goudron/ru-spelling-dictionary/releases/tag/v1.0.9).
The release publishes the source word list as `ru_RU.txt.gz`. RusSpell is
copyright © 2026 Valery Ledovskoy and licensed under MPL 2.0. The license and
notice are included in `LICENSE.RusSpell.txt`.

`ru_RU.bin` indexes the Russian words in `ru_ru.trie.gz` from `@cspell/dict-ru_ru@2.3.4`.
TypeMate reads it locally. The original sources and notices are at
[CSpell Russian dictionary, revision 7da066c](https://github.com/streetsidesoftware/cspell-dicts/tree/7da066c1edce7d916dd1439bd3f438717c1fff73/dictionaries/ru_RU).
The dictionary data is licensed under GPL-3.0-or-later. See the license and constituent notices in this directory.

To regenerate the indexes, install the pinned packages in a temporary directory
and download the RusSpell word list from the pinned release. The generator
verifies both source hashes.

```powershell
npm install --prefix $scratch @cspell/dict-ru_ru@2.3.4 cspell-trie-lib@8.17.5
node scripts/build-russian-spelling-dictionary.mjs "$scratch/node_modules/@cspell/dict-ru_ru/ru_ru.trie.gz" "$scratch/node_modules/cspell-trie-lib/dist/index.js"
node scripts/build-russian-spelling-dictionary.mjs "$scratch/ru_RU.txt.gz" "$scratch/node_modules/cspell-trie-lib/dist/index.js" russpell
```

## Missing spaces and productive adjectives

`ru-spacing.bin` is a gzip-compressed JSON index of word boundaries,
qualitative adjective forms, and spelling frequencies. It uses the [OpenCorpora morphological dictionary
from pymorphy3-dicts-ru 2.4.417150.4580142](https://pypi.org/project/pymorphy3-dicts-ru/2.4.417150.4580142/)
(revision 417150, [CC BY-SA 3.0](https://creativecommons.org/licenses/by-sa/3.0/))
and adjacent-word frequencies from the 5 December 2026
[Russian Tatoeba sentences export](https://tatoeba.org/en/downloads) by Tatoeba
contributors ([CC BY 2.0 FR](https://creativecommons.org/licenses/by/2.0/fr/)).
The derived index is distributed under CC BY-SA 3.0. It contains word forms
and inferred boundaries. The source sentences are omitted.

The generator compares the observed split to merged spellings and competing
boundaries. It also uses attested verb forms with the particle `не`, excluding
common sources of ambiguity such as the productive prefix `недо-`. Accepted
words, names and legitimate qualitative adjective forms keep precedence.
Suggested splits add a space while retaining the original letters and case.
Spelling suggestions use frequency bands for words attested at least three
times in the same corpus. The dictionary supplies the candidates.

To refresh the index offline, supply a copy of the compressed Tatoeba TSV.
Its SHA-256 is recorded in the result. The standard application build uses the
checked-in index with no additional dependencies.

```powershell
python scripts/build-russian-spelling-spacing.py rus_sentences.tsv.bz2
```

## Inflected forms

`ru-inflected-forms.bin` supplements the existing dictionaries with attested
noun and adjective forms. The import keeps unmarked case and number forms for
lemmas and paradigms already represented in the spelling dictionaries. It ships
only the missing spellings, with stress marks removed. It contains no definitions.

The source is the [1 October 2026 Russian Wiktionary snapshot][ru-forms-snapshot],
extracted by Wiktextract and published by SergeyShk for ruMorph. The source and
the derived list are licensed under [CC BY-SA 4.0][ru-forms-license]. The authors
are Russian Wiktionary contributors, credited in the history of each lemma's
article. The build script checks the snapshot's published SHA-256. It uses
Python 3 to decompress the source archive and has no runtime dependency on Python.

```powershell
node scripts/build-russian-inflected-forms.mjs ru-wiktionary-20261001.jsonl.xz
```

[ru-forms-snapshot]: https://huggingface.co/datasets/SergeyShk/rumorph-wiktionary
[ru-forms-license]: https://creativecommons.org/licenses/by-sa/4.0/

## Case government

`ru-case-government.bin` indexes attested noun and adjective forms using the
OpenCorpora revision and word counts already used by `ru-spacing.bin`. It
records genitive, dative and instrumental replacements when all parses agree
on the same form. Number and gender follow the dictionary paradigm. The
extension uses these entries after prepositions that take a specific case.
The index is distributed under CC BY-SA 3.0 with the same source attribution
as `ru-spacing.bin`.

`ru-agreement.bin` uses the same sources for adjacent adjective–noun pairs and
personal pronouns with indicative verbs. It records shared readings and a
replacement only when the dictionary paradigms agree on one spelling. The
index is distributed under CC BY-SA 3.0.

```powershell
python scripts/build-russian-case-government.py
```

## Interview vocabulary and names

- `typemate-ru.txt` contains selected conversational, marketing, product and
  regional vocabulary with attested word forms. The Kazakhstan entries follow
  Russian-language usage, including published examples of
  [national cuisine](https://www.gov.kz/org/turkestan-sandyk-mem-kysmet/documents/details/983272?lang=ru).
- `typemate-kz-terms.txt` is shared by TypeMate import and the local Sage
  correction service. Each line gives a display name followed by explicit
  Russian aliases separated by pipes. Do not add standalone generic words
  as aliases. No abbreviation is registered. Disabled aliases stay excluded
  from import. Capitalized names and ambiguous spellings belong in the
  spelling list below. Regional sources for both lists include
  [Visit Almaty](https://visitalmaty.kz/what-to-visit/),
  [Visit Astana](https://visitastana.kz/ru/about-city/24-and-48-hours-in-the-capital/),
  [Visit Shymkent](https://visit-shymkent.com/kulturno-istoricheskie-obekty/),
  [Shymkent Plaza](https://www.shymkentplaza.kz/),
  [MEGA](https://mega.kz/Tenant/MEGA-Silk-Way),
  [abr](https://www.abr.kz/), [Galanz](https://galanz.kz/) and
  [Halyk Market](https://hlb.halykbank.kz/market).
- `typemate-kz-names.txt` adds Russian spellings and common inflections of
  regional names, including Almaty streets, venues and waterways. Reference
  sources include the
  [Almaty street registry](https://almatyatau.kz/ru),
  [Almaty market and shopping centre directory](https://www.gov.kz/org/almaty-tourism/activities/7196?lang=ru),
  [official waterway inventory](https://www.gov.kz/org/maslihat-almaty/documents/details/1034518?lang=ru),
  and the [Bureau of National Statistics census names](https://stat.gov.kz/ru/news/azamat-i-aruzhan-samye-populyarnye-kazakhskie-imena-v-kazakhstane/).
- The Kyrgyzstan entries in `typemate-ru.txt` and `typemate-kg-names.txt`
  cover food, drinks, local vocabulary, places, markets and payment services.
  Reference sources include [Kyrgyz cuisine](https://travel.borboru.kg/guides/food/),
  [Shoro](https://www.shoro.kg/ru/products/drinks/),
  [the Bishkek city directory](https://www.bishkek.gov.kg/ru/post/16715),
  and the [ELQR operator](https://ipc.kg/digital-services/elqr/).
- The Uzbekistan entries in `typemate-ru.txt` and `typemate-uz-names.txt`
  cover the same interview topics, including mahallas, bazaars and retail brands.
  Reference sources include [Uzbekistan Travel](https://uzbekistan.travel/ru/v/gastronomicheskiy-turizm/),
  [Tashkent districts](https://tashkent.uz/ru/city/districts),
  [the national statistics committee](https://siat.stat.uz/data/290/?lang=ru),
  and [Uzum](https://uzum.com/ru/company/history/).
- `kazakhstan-kato-names.txt` extracts words from the Russian names of
  administrative units and settlements in the
  [Bureau of National Statistics KATO workbook](https://stat.gov.kz/ru/classifiers/statistical/21/#classifiers-199)
  dated 17 November 2026, under the [Bureau's reuse terms](https://stat.gov.kz/ru/description/).
- `kazakhstan-geonames-names.txt` extracts Russian names of water and terrain
  features from the `KZ.zip` country export and `alternatenames/KZ.zip`
  [GeoNames dumps](https://download.geonames.org/export/dump/) retrieved on
  4 December 2026. © GeoNames, [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).
- `kyrgyzstan-geonames-names.txt` and `uzbekistan-geonames-names.txt` add Russian
  names of administrative areas, settlements, water and terrain features from
  the corresponding `KG.zip` and `UZ.zip` country and alternate-name
  [GeoNames dumps](https://download.geonames.org/export/dump/) retrieved on
  4 December 2026. © GeoNames, [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).
- `almaty-osm-names.txt` is a name-only adaptation of
  [OpenStreetMap](https://www.openstreetmap.org/copyright) data from
  4 December 2026. © OpenStreetMap contributors,
  [Open Database License 1.0](https://opendatacommons.org/licenses/odbl/1-0/).

The checker uses the generated name lists to recognize capitalized spellings in
transcripts. It uses the Russian word dictionaries for replacement suggestions.

To regenerate the Kyrgyzstan and Uzbekistan lists, pass the country export and
the matching ZIP from the `alternatenames` directory.

```powershell
python scripts/build-russian-place-dictionaries.py --geonames-country KG KG.zip KG-alternates.zip
python scripts/build-russian-place-dictionaries.py --geonames-country UZ UZ.zip UZ-alternates.zip
```

To regenerate the Kazakhstan lists, run the script with the KATO workbook, both
GeoNames exports and the following two JSON outputs from Overpass. The bounds
cover Almaty and nearby settlements.

```powershell
python scripts/build-russian-place-dictionaries.py KATO.xlsx KZ.zip KZ-alternates.zip almaty-geo.json almaty-venues.json
```

```text
[out:json][timeout:60];
(
  way[highway][name](43.06,76.68,43.44,77.23);
  nwr[waterway][name](43.06,76.68,43.44,77.23);
  nwr[place][name](43.06,76.68,43.44,77.23);
  nwr[natural~"^(peak|water|valley|ridge|saddle|spring|cliff|cave_entrance)$"][name](43.06,76.68,43.44,77.23);
  nwr[railway~"^(station|halt)$"][name](43.06,76.68,43.44,77.23);
);
out tags;
```

```text
[out:json][timeout:60];
(
  nwr[amenity~"^(cafe|restaurant|fast_food|food_court|bar|pub|cinema|theatre|marketplace|bank)$"][name](43.06,76.68,43.44,77.23);
  nwr[shop~"^(mall|department_store|supermarket|convenience|bakery|chemist|electronics)$"][name](43.06,76.68,43.44,77.23);
  nwr[tourism~"^(attraction|museum|aquarium|zoo|gallery|theme_park|hotel)$"][name](43.06,76.68,43.44,77.23);
  nwr[leisure~"^(park|stadium|sports_centre|water_park)$"][name](43.06,76.68,43.44,77.23);
);
out tags;
```
