"""Build a compact case index for attested Russian nouns and adjectives."""

from functools import cache
import gzip
import json
from pathlib import Path

import pymorphy3


DICTIONARIES = Path(__file__).resolve().parents[1] / "vscode-extension/typemate-vscode/dictionaries"
CASES = (("gent", "gen1", "gen2"), ("datv",), ("ablt",))
PARTS = {"NOUN": "n", "ADJF": "a"}
GENDER = {"masc": 1, "femn": 2, "neut": 4}
EXCLUDED = {"Name", "Surn", "Patr", "Geox", "Orgn", "Trad", "Abbr", "Erro", "Dist", "Apro", "Anum"}


def build_index(morph, vocabulary):
    dictionary = morph.dictionary

    @cache
    def paradigm(para_id):
        return dictionary.build_paradigm_info(para_id)

    entries = {}
    for word in sorted(vocabulary):
        readings = []
        for exact, analyses in dictionary.words.similar_items(word, morph.char_substitutes):
            for para_id, index in analyses:
                tag = dictionary.build_tag_info(para_id, index)
                stem = dictionary.build_stem(dictionary.paradigms[para_id], index, exact)
                readings.append((tag, stem, paradigm(para_id)))
        parts = {tag.POS for tag, _, _ in readings}
        if len(parts) != 1 or not parts <= PARTS.keys() or any(
                not tag.case or not tag.number or EXCLUDED & tag.grammemes for tag, _, _ in readings):
            continue

        shapes = 0
        for tag, _, _ in readings:
            shapes |= 8 if tag.number == "plur" else GENDER.get(tag.gender, 0)
        replacements = []
        for valid_cases in CASES:
            if any(tag.case in valid_cases for tag, _, _ in readings):
                replacements.append("")
                continue
            candidates = set()
            for tag, stem, forms in readings:
                matching = {prefix + stem + suffix for prefix, form_tag, suffix in forms
                            if form_tag.case == valid_cases[0] and form_tag.number == tag.number
                            and form_tag.gender == tag.gender and not EXCLUDED & form_tag.grammemes}
                if not matching:
                    candidates.clear()
                    break
                candidates.update(matching)
            replacements.append(candidates.pop() if len(candidates) == 1 else "")

        entries[word] = [PARTS[parts.pop()], shapes, *replacements]
    return entries


def main():
    morphology = pymorphy3.MorphAnalyzer(lang="ru")
    with gzip.open(DICTIONARIES / "ru-spacing.bin", "rt", encoding="utf-8") as source:
        spacing = json.load(source)
    if morphology.dictionary.meta["source_revision"] != spacing["openCorporaRevision"]:
        raise ValueError("Use the same OpenCorpora revision as the bundled spelling index.")
    entries = build_index(morphology, spacing["frequencies"])
    payload = json.dumps({"version": 1, "entries": entries}, ensure_ascii=False, separators=(",", ":"))
    output = DICTIONARIES / "ru-case-government.bin"
    output.write_bytes(gzip.compress(payload.encode("utf-8"), mtime=0))
    print(f"Indexed {len(entries):,} nominal word forms for case government.")


if __name__ == "__main__":
    main()
