"""Build the offline Russian case and agreement indexes from attested forms."""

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
VARIANT = {"V-oy", "V-ey", "V-ie", "V-be", "Infr", "Arch", "Slng"}
AGREEMENT_SHAPES = ("masc", "femn", "neut", "plur")
PERSONS = ("1per", "2per", "3per")
AGREEMENT_CASES = (("nomn", None), ("accs", "anim"), ("accs", "inan"))


def agreement_shape(tag):
    return "plur" if tag.number == "plur" else str(tag.gender or "")


def nominal_agreement(readings, shapes):
    # A genitive reading may be a complement of the adjective rather than its head.
    if not shapes or shapes & (shapes - 1) or any(tag.case not in {"nomn", "accs"} for tag, _, _ in readings):
        return None
    slots = [index for index, (case, animacy) in enumerate(AGREEMENT_CASES)
             if any(tag.case == case and (not animacy or tag.animacy == animacy) for tag, _, _ in readings)]
    return [shapes.bit_length() - 1, slots] if slots else None


def unique_replacement(readings, matches):
    candidates = set()
    for tag, stem, forms in readings:
        matching = {prefix + stem + suffix for prefix, form_tag, suffix in forms
                    if not (EXCLUDED | VARIANT) & form_tag.grammemes and matches(tag, form_tag)}
        if not matching:
            return ""
        candidates.update(matching)
    return candidates.pop() if len(candidates) == 1 else ""


def adjective_agreement(readings, shapes):
    tables = []
    for case, animacy in AGREEMENT_CASES:
        same_case = [reading for reading in readings if reading[0].case == case]
        tables.append([unique_replacement(same_case, lambda source, target:
                       target.POS == "ADJF" and target.case == case and agreement_shape(target) == shape
                       and (not animacy or not target.animacy or target.animacy == animacy)
                       and ("Supr" in target.grammemes) == ("Supr" in source.grammemes))
                       for shape in AGREEMENT_SHAPES] if same_case else None)
    return [shapes, tables] if any(tables) else None


def pronoun_agreement(readings):
    subjects = {(tag.number, tag.person, tag.gender or "") for tag, _, _ in readings}
    if len(subjects) != 1 or any(tag.case != "nomn" for tag, _, _ in readings):
        return None
    number, person, gender = subjects.pop()
    return [number, person, gender] if person and number else None


def verb_agreement(readings):
    tenses = {tag.tense for tag, _, _ in readings}
    if len(tenses) != 1 or any(tag.mood != "indc" or {"Impe", "Impx"} & tag.grammemes
                              for tag, _, _ in readings):
        return None
    tense = tenses.pop()
    if tense not in {"past", "pres", "futr"}:
        return None
    forms = {}
    if tense == "past":
        for shape in AGREEMENT_SHAPES:
            forms[shape] = unique_replacement(readings, lambda _, target:
                target.POS == "VERB" and target.mood == "indc" and target.tense == tense
                and agreement_shape(target) == shape)
    else:
        for number in ("sing", "plur"):
            for person in PERSONS:
                forms[number + person] = unique_replacement(readings, lambda _, target:
                    target.POS == "VERB" and target.mood == "indc" and target.tense == tense
                    and target.number == number and target.person == person)
    return [tense == "past", forms]


def build_index(morph, vocabulary):
    dictionary = morph.dictionary

    @cache
    def paradigm(para_id):
        return dictionary.build_paradigm_info(para_id)

    entries = {}
    agreement = {key: {} for key in ("nouns", "adjectives", "subjects", "verbs", "prepositions")}
    # The frequency index omits single-letter words, including subject pronouns.
    for word in sorted(set(vocabulary) | set("абвгдеёжзийклмнопрстуфхцчшщъыьэюя")):
        readings = []
        for exact, analyses in dictionary.words.similar_items(word, morph.char_substitutes):
            for para_id, index in analyses:
                tag = dictionary.build_tag_info(para_id, index)
                stem = dictionary.build_stem(dictionary.paradigms[para_id], index, exact)
                readings.append((tag, stem, paradigm(para_id)))
        parts = {tag.POS for tag, _, _ in readings}
        if "PREP" in parts:
            agreement["prepositions"][word] = True
        if parts == {"NPRO"}:
            subject = pronoun_agreement(readings)
            if subject:
                agreement["subjects"][word] = subject
        if parts == {"VERB"} and not any(EXCLUDED & tag.grammemes for tag, _, _ in readings):
            verb = verb_agreement(readings)
            if verb:
                agreement["verbs"][word] = verb
        if len(parts) != 1 or not parts <= PARTS.keys() or any(
                not tag.case or not tag.number or EXCLUDED & tag.grammemes for tag, _, _ in readings):
            continue

        shapes = 0
        for tag, _, _ in readings:
            shapes |= 8 if tag.number == "plur" else GENDER.get(tag.gender, 0)
        part = parts.pop()
        if part == "NOUN":
            noun = nominal_agreement(readings, shapes)
            if noun:
                agreement["nouns"][word] = noun
        else:
            adjective = adjective_agreement(readings, shapes)
            if adjective:
                agreement["adjectives"][word] = adjective
        if word not in vocabulary:
            continue
        replacements = []
        for valid_cases in CASES:
            if any(tag.case in valid_cases for tag, _, _ in readings):
                replacements.append("")
                continue
            replacements.append(unique_replacement(readings, lambda source, target:
                target.case == valid_cases[0] and target.number == source.number
                and target.gender == source.gender and target.POS == source.POS
                and ("Supr" in target.grammemes) == ("Supr" in source.grammemes)))

        entries[word] = [PARTS[part], shapes, *replacements]
    return entries, agreement


def write_index(name, data):
    payload = json.dumps({"version": 1, **data}, ensure_ascii=False, separators=(",", ":"))
    (DICTIONARIES / name).write_bytes(gzip.compress(payload.encode("utf-8"), mtime=0))


def main():
    morphology = pymorphy3.MorphAnalyzer(lang="ru")
    with gzip.open(DICTIONARIES / "ru-spacing.bin", "rt", encoding="utf-8") as source:
        spacing = json.load(source)
    if morphology.dictionary.meta["source_revision"] != spacing["openCorporaRevision"]:
        raise ValueError("Use the same OpenCorpora revision as the bundled spelling index.")
    entries, agreement = build_index(morphology, spacing["frequencies"])
    write_index("ru-case-government.bin", {"entries": entries})
    write_index("ru-agreement.bin", agreement)
    print(f"Indexed {len(entries):,} nominal forms and {sum(map(len, agreement.values())):,} agreement entries.")


if __name__ == "__main__":
    main()
