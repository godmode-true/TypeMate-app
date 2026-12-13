#!/usr/bin/env python3
"""Russian word-form proposals for TypeMate find/replace autocorrect."""

from __future__ import annotations

import json
import re
from functools import lru_cache
from typing import Any

_CYRILLIC_WORD = re.compile(r"^[А-ЯЁа-яё]+$")
_CYRILLIC_COMPOUND = re.compile(r"^[А-ЯЁа-яё]+(?:-[А-ЯЁа-яё]+)+$")
_WRAPPING_QUOTE_PAIRS = (
    ('"', '"'),
    ("'", "'"),
    ("“", "”"),
    ("„", "“"),
    ("«", "»"),
)
_MORPH = None

_SIMILARITY_TOKEN = re.compile(r"[A-Za-zА-ЯЁа-яё]+(?:-[A-Za-zА-ЯЁа-яё]+)*")
_SIMILARITY_ENDINGS = (
    "иями",
    "ями",
    "ами",
    "иях",
    "ах",
    "ях",
    "ией",
    "ов",
    "ев",
    "ей",
    "ам",
    "ям",
    "ом",
    "ем",
    "ой",
    "ою",
    "ею",
    "ий",
    "ый",
    "ая",
    "ое",
    "а",
    "я",
    "у",
    "ю",
    "е",
    "ы",
    "и",
)
_SIMILARITY_CONFUSION_GROUPS = (
    frozenset("бп"),
    frozenset("вф"),
    frozenset("гкх"),
    frozenset("дт"),
    frozenset("жшщ"),
    frozenset("зсц"),
    frozenset("ао"),
    frozenset("еиэ"),
    frozenset("иый"),
)

# Surface forms useful for transcript autocorrect (skip participles/gerunds/short adj).
_USEFUL_POS = {
    "NOUN",
    "ADJF",
    "INFN",
    "VERB",
    "NPRO",
}

# POS guesses that are almost never right for OOV drug/brand names in find/replace.
_NON_LEXICAL_POS = {"PRTS", "PRTF", "ADJS", "GRND", "COMP", "ADVB"}

# Hard masculine inanimate prototypes used when pymorphy invents a participle/verb
# reading for an unknown technical term (дапаглисан → *дапаглисать).
_PROTOTYPE_NOUNS = (
    ("флозин", "магазин"),
    ("стан", "капкан"),
    ("сан", "ресторан"),
    ("зан", "ресторан"),
    ("зин", "магазин"),
    ("мин", "витамин"),
    ("лин", "инсулин"),
    ("рин", "аспирин"),
    ("тин", "креатин"),
    ("дин", "пиридин"),
    ("ан", "ресторан"),
    ("ян", "район"),
    ("он", "балкон"),
    ("ен", "сезон"),
    ("ун", "капкан"),
    ("ин", "магазин"),
    ("ит", "кредит"),
    ("ат", "аппарат"),
    ("ет", "балет"),
    ("ид", "оксид"),
    ("ол", "протокол"),
    ("ал", "журнал"),
)


def _get_morph():
    global _MORPH
    if _MORPH is None:
        import pymorphy3

        _MORPH = pymorphy3.MorphAnalyzer()
    return _MORPH


def strip_wrapping_quotes(value: str) -> str:
    """Remove one layer of straight/typographic quotes around a replacement word."""
    text = (value or "").strip()
    for left, right in _WRAPPING_QUOTE_PAIRS:
        if text.startswith(left) and text.endswith(right) and len(text) > len(left) + len(right):
            inner = text[len(left) : len(text) - len(right)].strip()
            if inner:
                return inner
    return text


def normalize_word(value: str) -> str:
    return strip_wrapping_quotes(value).replace("ё", "е").replace("Ё", "Е")


def normalize_similarity_word(value: str) -> str:
    """Normalize a document token for local ASR-spelling similarity."""
    return normalize_word(value).strip().lower()


def _similarity_stem(value: str) -> str:
    word = normalize_similarity_word(value)
    for ending in _SIMILARITY_ENDINGS:
        if len(word) > len(ending) + 3 and word.endswith(ending):
            return word[: -len(ending)]
    return word


def _similarity_substitution_cost(left: str, right: str) -> float:
    if left == right:
        return 0.0
    if left in "ьъ" or right in "ьъ":
        return 0.4
    for group in _SIMILARITY_CONFUSION_GROUPS:
        if left in group and right in group:
            return 0.62
    return 1.0


def weighted_damerau_levenshtein(left: str, right: str) -> float:
    """A small weighted edit distance tuned for common Russian ASR confusions."""
    left = normalize_similarity_word(left)
    right = normalize_similarity_word(right)
    if left == right:
        return 0.0
    if not left:
        return float(len(right))
    if not right:
        return float(len(left))

    rows = len(left) + 1
    cols = len(right) + 1
    distance = [[0.0] * cols for _ in range(rows)]
    for row in range(rows):
        distance[row][0] = float(row)
    for col in range(cols):
        distance[0][col] = float(col)

    for row in range(1, rows):
        for col in range(1, cols):
            delete_cost = 0.4 if left[row - 1] in "ьъ" else 1.0
            insert_cost = 0.4 if right[col - 1] in "ьъ" else 1.0
            distance[row][col] = min(
                distance[row - 1][col] + delete_cost,
                distance[row][col - 1] + insert_cost,
                distance[row - 1][col - 1]
                + _similarity_substitution_cost(left[row - 1], right[col - 1]),
            )
            if (
                row > 1
                and col > 1
                and left[row - 1] == right[col - 2]
                and left[row - 2] == right[col - 1]
            ):
                distance[row][col] = min(distance[row][col], distance[row - 2][col - 2] + 0.75)
    return distance[-1][-1]


def _common_prefix_length(left: str, right: str) -> int:
    length = 0
    for left_char, right_char in zip(left, right):
        if left_char != right_char:
            break
        length += 1
    return length


def suggest_similar_words(find_terms: list[str], document_text: str, limit: int = 5) -> dict[str, Any]:
    """Return likely alternate ASR spellings that actually occur in the document."""
    anchors = [normalize_similarity_word(term) for term in find_terms]
    anchors = [term for term in anchors if len(term) >= 4 and _SIMILARITY_TOKEN.fullmatch(term)]
    if not anchors:
        return {"ok": True, "candidates": [], "engine": "local-weighted-edit"}

    primary = anchors[0]
    excluded = set(anchors)
    primary_stem = _similarity_stem(primary)
    surfaces: dict[str, dict[str, Any]] = {}
    for match in _SIMILARITY_TOKEN.finditer(document_text or ""):
        surface = match.group(0)
        normalized = normalize_similarity_word(surface)
        if len(normalized) < 4 or normalized in excluded:
            continue
        item = surfaces.setdefault(normalized, {"count": 0, "surfaces": {}})
        item["count"] += 1
        item["surfaces"][surface] = item["surfaces"].get(surface, 0) + 1

    ranked: list[dict[str, Any]] = []
    for normalized, item in surfaces.items():
        if abs(len(normalized) - len(primary)) > max(3, round(max(len(normalized), len(primary)) * 0.35)):
            continue
        # Ordinary inflections of the typed spelling belong in the morphology table,
        # not in the alternate-ASR-spelling chips.
        if _similarity_stem(normalized) == primary_stem:
            continue

        distance = weighted_damerau_levenshtein(primary, normalized)
        max_length = max(len(primary), len(normalized))
        score = 1.0 - (distance / max_length)
        prefix = _common_prefix_length(primary, normalized)
        qualifies = (score >= 0.58 and prefix >= 2) or (score >= 0.48 and prefix >= 4)
        if not qualifies:
            continue

        best_surface = sorted(
            item["surfaces"].items(),
            key=lambda pair: (-pair[1], pair[0].lower(), pair[0]),
        )[0][0]
        ranked.append(
            {
                "word": best_surface,
                "count": int(item["count"]),
                "score": round(score, 4),
                "distance": round(distance, 3),
                "prefix": prefix,
            }
        )

    ranked.sort(
        key=lambda item: (
            -float(item["score"]),
            -int(item["prefix"]),
            -int(item["count"]),
            normalize_similarity_word(str(item["word"])),
        )
    )

    selected: list[dict[str, Any]] = []
    seen_stems: set[str] = set()
    for candidate in ranked:
        stem = _similarity_stem(str(candidate["word"]))
        if stem in seen_stems:
            continue
        seen_stems.add(stem)
        selected.append(candidate)
        if len(selected) >= max(1, min(int(limit or 5), 10)):
            break

    return {"ok": True, "candidates": selected, "engine": "local-weighted-edit"}


def is_single_cyrillic_word(value: str) -> bool:
    text = normalize_word(value)
    return bool(text) and bool(_CYRILLIC_WORD.match(text))


def is_cyrillic_compound_word(value: str) -> bool:
    """Hyphenated Russian tokens like алма-ата / черно-белый."""
    text = normalize_word(value)
    return bool(text) and bool(_CYRILLIC_COMPOUND.match(text))


def is_cyrillic_find_token(value: str) -> bool:
    return is_single_cyrillic_word(value) or is_cyrillic_compound_word(value)


def _split_hyphen_compound(value: str) -> tuple[str, str] | tuple[None, str]:
    text = normalize_word(value).lower().replace("ё", "е")
    if "-" not in text:
        return None, text
    parts = [part for part in text.split("-") if part]
    if len(parts) < 2:
        return None, text
    return "-".join(parts[:-1]), parts[-1]


def preserve_case(template: str, value: str) -> str:
    """Copy letter-case pattern from template onto value (incl. brands like ГлиДиа)."""
    raw = strip_wrapping_quotes(template)
    form = value or ""
    if not form:
        return form
    if not raw:
        return form.lower()
    if raw.isupper():
        return form.upper()

    raw_letters = [ch for ch in raw if ch.isalpha()]
    chars = list(form)
    letter_index = 0
    for index, ch in enumerate(chars):
        if not ch.isalpha():
            continue
        if letter_index < len(raw_letters):
            tmpl = raw_letters[letter_index]
            chars[index] = ch.upper() if tmpl.isupper() else ch.lower()
            letter_index += 1
        else:
            chars[index] = ch.lower()
    return "".join(chars)


def _pair_is_identity(find_form: str, replacement_form: str) -> bool:
    """True when the pair would be a no-op autocorrect (left == right exactly)."""
    return (find_form or "") == (replacement_form or "")


def _append_pair(
    pairs: list[dict[str, str]],
    seen: set[str],
    find_form: str,
    replacement_form: str,
) -> None:
    if not find_form or find_form in seen:
        return
    find_norm = normalize_word(find_form)
    replace_norm = normalize_word(replacement_form)
    if not is_cyrillic_find_token(find_norm) or not is_cyrillic_find_token(replace_norm):
        return
    if _pair_is_identity(find_form, replacement_form):
        return
    seen.add(find_form)
    pairs.append(
        {
            "find": find_form,
            "replacement": replacement_form,
            # ASCII arrow: Windows console/file redirection often uses cp125x
            # and crashes on U+2192 before any pairs reach TypeMate.
            "label": f"{find_form} -> {replacement_form}",
        }
    )


def _same_lemma_typed_pairs(find_raw: str, replacement_raw: str, find_lemma: str, replace_lemma: str) -> dict[str, Any]:
    """When find/replace are forms of one word, paradigm expansion is all identities."""
    surface_find = normalize_word(find_raw).lower()
    typed_replacement = normalize_word(replacement_raw).lower()
    displayed = preserve_case(replacement_raw, typed_replacement)
    pairs: list[dict[str, str]] = []
    seen: set[str] = set()
    _append_pair(pairs, seen, surface_find, displayed)
    return {
        "ok": True,
        "pairs": pairs,
        "findLemma": find_lemma,
        "replaceLemma": preserve_case(replacement_raw, replace_lemma),
        "engine": "pymorphy3",
    }


def common_prefix_len(left: str, right: str) -> int:
    limit = min(len(left), len(right))
    index = 0
    while index < limit and left[index] == right[index]:
        index += 1
    return index


def map_by_analogy(source: str, known_from: str, known_to: str) -> str | None:
    """Map source the same way known_from transforms into known_to."""
    source = normalize_word(source).lower()
    known_from = normalize_word(known_from).lower()
    known_to = normalize_word(known_to).lower()
    if not source or not known_from or not known_to:
        return None

    stem_len = common_prefix_len(known_from, known_to)
    dropped = known_from[stem_len:]
    added = known_to[stem_len:]

    if dropped:
        if source.endswith(dropped):
            return source[: len(source) - len(dropped)] + added
        if len(source) == len(known_from):
            return source[:stem_len] + added
        return None

    if len(source) == len(known_from):
        return source[:stem_len] + added
    return source + added


def _analyzer_name(parse: Any) -> str:
    if not parse or not getattr(parse, "methods_stack", None):
        return ""
    return type(parse.methods_stack[0][0]).__name__


def _is_guessed_parse(parse: Any) -> bool:
    return _analyzer_name(parse) in {
        "KnownSuffixAnalyzer",
        "UnknownPrefixAnalyzer",
        "UnknAnalyzer",
        "FakeDictionary",
    }


def _surface_suggests_name_or_term(raw: str) -> bool:
    """Quoted or capitalized replacements are usually brands/titles, not verbs."""
    text = (raw or "").strip()
    if not text:
        return False
    bare = strip_wrapping_quotes(text)
    if bare != text:
        return True
    if bare.isupper() and len(bare) >= 4:
        return True
    return bare[:1].isupper()


def _looks_like_technical_noun(word: str) -> bool:
    text = normalize_word(word).lower()
    if len(text) < 5:
        return False
    if text[-1:] in {"а", "я", "у", "ю", "е", "ё", "и", "ы", "о", "ь"}:
        return False
    for suffix, _prototype in _PROTOTYPE_NOUNS:
        if text.endswith(suffix):
            return True
    return len(text) >= 8


def _prototype_noun_for(word: str) -> str:
    text = normalize_word(word).lower()
    for suffix, prototype in _PROTOTYPE_NOUNS:
        if text.endswith(suffix):
            return prototype
    return "магазин"


_VOWEL_FINAL = frozenset("аяуюеёиыоь")


def _should_force_technical_noun(
    word: str,
    parse: Any | None,
    *,
    surface_hint: bool = False,
) -> bool:
    text = normalize_word(word).lower()
    # Hard-masc prototypes (магазин) must not run on -а/-я names: сенна→*сеннаа.
    if text[-1:] in _VOWEL_FINAL:
        return False
    if not (surface_hint or _looks_like_technical_noun(word)):
        return False
    if parse is None:
        return True
    if not _is_guessed_parse(parse):
        return False

    pos = str(parse.tag.POS or "")
    if pos in _NON_LEXICAL_POS or pos in {"INFN", "VERB"}:
        return True

    # Fake name readings rewrite the lemma (дапаглисан → дапаглисана).
    if pos == "NOUN" and ("Name" in parse.tag or "Surn" in parse.tag or "Patr" in parse.tag):
        lemma = normalize_word(parse.normal_form).lower()
        surface = normalize_word(word).lower()
        return bool(lemma) and lemma != surface

    return False


def _looks_like_full_adjective(word: str) -> bool:
    """True for long-form adjective surfaces (хорошую, синяя), not short ADJS or -а nouns."""
    text = normalize_word(word).lower()
    if len(text) < 5:
        return False
    return text.endswith(
        (
            "ый",
            "ий",
            "ой",
            "ая",
            "яя",
            "ое",
            "ее",
            "ую",
            "юю",
            "ого",
            "его",
            "ому",
            "ему",
            "ым",
            "им",
            "ом",
            "ем",
            "ой",
            "ей",
            "ою",
            "ею",
            "ые",
            "ие",
            "ых",
            "их",
            "ыми",
            "ими",
        )
    )


def _guess_feminine_a_nominative(word: str) -> str | None:
    """Best-effort nominative for hard -а / soft -я noun surfaces."""
    text = normalize_word(word).lower()
    if len(text) < 3:
        return None
    if text.endswith(("а", "я")):
        return text
    # Adjective endings must be checked before single -у/-ю (хорошую ≠ *хорошуя).
    if text.endswith("ую") and len(text) > 4:
        return text[: -2] + "ая"
    if text.endswith("юю") and len(text) > 4:
        return text[: -2] + "яя"
    for ending, nom_vowel in (
        ("ами", "а"),
        ("ями", "я"),
        ("ах", "а"),
        ("ях", "я"),
        ("ам", "а"),
        ("ям", "я"),
        ("ою", "а"),
        ("ею", "я"),
        ("ой", "а"),
        ("ей", "я"),
        ("у", "а"),
        ("ю", "я"),
        ("ы", "а"),
        ("и", "я"),
        ("е", "а"),
    ):
        if text.endswith(ending) and len(text) > len(ending) + 2:
            return text[: -len(ending)] + nom_vowel
    return None


def _should_use_feminine_a_noun(
    word: str,
    parse: Any | None,
    *,
    surface_hint: bool = False,
) -> bool:
    """OOV brands like Сенна are often guessed as short adj (сенный); use -а noun paradigm."""
    text = normalize_word(word).lower()
    # Full adjectives (урсодезоксихолевую) must keep the ADJF paradigm — never -а nouns.
    if _looks_like_full_adjective(text):
        return False

    nominative = text
    if parse is not None and str(parse.tag.POS or "") == "NOUN" and "femn" in parse.tag:
        nominative = normalize_word(parse.normal_form).lower() or text
    if not nominative.endswith(("а", "я")):
        nominative = _guess_feminine_a_nominative(text) or ""
    if len(nominative) < 4 or not nominative.endswith(("а", "я")):
        return False
    # Nominative recovered from an adjective surface (хорошую→хорошая) is not a noun.
    if _looks_like_full_adjective(nominative):
        return False

    if parse is None:
        return True
    if not _is_guessed_parse(parse):
        # Keep dictionary nouns/adjectives (эластаза, хороша) on the normal path.
        return False

    pos = str(parse.tag.POS or "")
    # Full ADJF keeps its own paradigm; only short ADJS / verbs get the -а noun fallback.
    if pos == "ADJF":
        return False
    if pos in _NON_LEXICAL_POS or pos in {"ADJS", "INFN", "VERB"}:
        return True
    if pos == "NOUN" and "masc" in parse.tag:
        return True
    if pos == "NOUN" and "femn" in parse.tag:
        return False
    return surface_hint


def _feminine_a_prototype_for(lemma: str) -> str:
    text = normalize_word(lemma).lower()
    return "партия" if text.endswith("я") else "машина"


def _is_truncated_masc_genitive_reading(parse: Any, word: str) -> bool:
    """True when эластаза is misread as genitive of masculine эластаз."""
    if parse is None:
        return False
    tag = parse.tag
    if str(tag.POS or "") != "NOUN" or "masc" not in tag:
        return False
    surface = normalize_word(word).lower()
    lemma = normalize_word(parse.normal_form).lower()
    if not surface or not lemma or surface == lemma:
        return False
    if surface[-1:] not in {"а", "я", "у", "ю", "е", "ы", "и"}:
        return False
    if lemma + "а" == surface or lemma + "я" == surface:
        return True
    if "gent" in tag and surface.startswith(lemma) and len(surface) - len(lemma) <= 2:
        return True
    return False


def _score_parse(
    parse: Any,
    *,
    word: str = "",
    match: Any | None = None,
    prefer_known: bool = False,
) -> float:
    score = float(getattr(parse, "score", 0.0) or 0.0)
    tag = parse.tag
    pos = str(tag.POS or "")
    method = _analyzer_name(parse)
    word = normalize_word(word).lower()
    last = word[-1:] if word else ""
    guessed = method in {
        "KnownSuffixAnalyzer",
        "UnknownPrefixAnalyzer",
        "UnknAnalyzer",
        "FakeDictionary",
    }
    truncated_masc = _is_truncated_masc_genitive_reading(parse, word)

    if pos in _USEFUL_POS:
        score += 2.0
    if pos in {"NOUN", "ADJF", "INFN"}:
        score += 0.8
    if pos == "ADJF" and _looks_like_full_adjective(word):
        # OOV medical adjectives (…холевую) are often also tagged as femn nouns.
        score += 2.4
    if pos == "NOUN" and _looks_like_full_adjective(word):
        score -= 1.6
    if pos in _NON_LEXICAL_POS:
        # Prefer never starting find/replace paradigms from short participles etc.
        score -= 3.5 if guessed else 1.5
    if "Name" in tag or "Surn" in tag or "Patr" in tag:
        # Prefer common-noun readings for technical terms, but keep -а/-я name/a-noun
        # paradigms when the surface form itself points there.
        if last in {"а", "я", "у", "ю"} or word.endswith(("ой", "ей", "ою", "ею", "ам", "ям", "ами", "ями", "ах", "ях")):
            score -= 0.3
        else:
            score -= 2.2
    if "Geox" in tag or "Orgn" in tag or "Trad" in tag:
        score -= 0.8
    if prefer_known and method == "DictionaryAnalyzer" and not (
        "Name" in tag or "Surn" in tag or "Patr" in tag
    ):
        # Do not let dictionary masc genitive of a truncated stem beat feminine -а/-я.
        if not truncated_masc:
            score += 1.5
    if guessed:
        score -= 0.25
    if truncated_masc:
        score -= 4.0
    if pos == "NOUN" and "inan" in tag and "masc" in tag and last not in {"а", "я", "у", "ю", "е", "и", "ы", "о"}:
        score += 1.4
    if pos == "NOUN" and "femn" in tag and last in {"а", "я", "у", "ю"}:
        score += 1.8
        if "nomn" in tag:
            score += 1.2
    if match is not None:
        match_tag = match.tag
        if tag.POS and tag.POS == match_tag.POS:
            score += 3.0
        if tag.gender and tag.gender == match_tag.gender:
            score += 1.0
        if tag.number and tag.number == match_tag.number:
            score += 0.5
        if tag.case and tag.case == match_tag.case:
            score += 1.2
        if bool(tag.animacy) and tag.animacy == match_tag.animacy:
            score += 0.3
    return score


def choose_parse(word: str, *, match: Any | None = None, prefer_known: bool = False) -> Any | None:
    morph = _get_morph()
    normalized = normalize_word(word).lower()
    parses = morph.parse(normalized)
    if not parses:
        return None
    return max(
        parses,
        key=lambda parse: _score_parse(parse, word=normalized, match=match, prefer_known=prefer_known),
    )


def _inflection_grammemes(tag: Any) -> set[str]:
    keep = set()
    for grammeme in (
        "nomn",
        "gent",
        "datv",
        "accs",
        "ablt",
        "loct",
        "voct",
        "sing",
        "plur",
        "masc",
        "femn",
        "neut",
        "1per",
        "2per",
        "3per",
        "pres",
        "past",
        "futr",
        "indc",
        "impr",
        "incl",
        "excl",
        "inan",
        "anim",
        "impf",
        "perf",
        "tran",
        "intr",
    ):
        if grammeme in tag.grammemes:
            keep.add(grammeme)
    return keep


def _is_useful_lexeme_form(parse: Any) -> bool:
    pos = str(parse.tag.POS or "")
    if pos not in _USEFUL_POS:
        return False
    # Skip short adjectival forms (хорош) — they map poorly for autocorrect.
    if pos == "ADJS":
        return False
    return True


def _lexeme_forms(parse: Any) -> list[Any]:
    morph = _get_morph()
    forms: list[Any] = []
    seen: set[str] = set()
    for form in morph.get_lexeme(parse):
        if not _is_useful_lexeme_form(form):
            continue
        key = form.word.lower().replace("ё", "е")
        if key in seen:
            continue
        seen.add(key)
        forms.append(form)
    return forms


def _forms_via_prototype(lemma: str, prototype: str) -> list[Any]:
    """Map a known prototype lexeme onto an OOV lemma by ending analogy."""
    surface = normalize_word(lemma).lower()
    proto_parse = choose_parse(prototype, prefer_known=True)
    if proto_parse is None:
        return []

    class _Form:
        __slots__ = ("word", "tag")

        def __init__(self, word: str, tag: Any) -> None:
            self.word = word
            self.tag = tag

    forms: list[Any] = []
    seen: set[str] = set()
    for proto_form in _lexeme_forms(proto_parse):
        mapped = map_by_analogy(surface, prototype, proto_form.word)
        if not mapped:
            continue
        key = mapped.lower().replace("ё", "е")
        if key in seen or not _CYRILLIC_WORD.match(key):
            continue
        seen.add(key)
        forms.append(_Form(key, proto_form.tag))
    return forms


def _technical_noun_lexeme(lemma: str) -> list[Any]:
    """Build noun case forms for an OOV lemma via a known hard-masc prototype."""
    surface = normalize_word(lemma).lower()
    return _forms_via_prototype(surface, _prototype_noun_for(surface))


def _feminine_a_noun_lexeme(lemma: str) -> list[Any]:
    """Build -а/-я noun case forms for OOV names (Сенна, Тражента, …)."""
    surface = normalize_word(lemma).lower()
    if not surface.endswith(("а", "я")):
        guessed = _guess_feminine_a_nominative(surface)
        surface = guessed or surface
    return _forms_via_prototype(surface, _feminine_a_prototype_for(surface))


def _lemma_parse_preserves_class(surface_parse: Any, lemma_parse: Any) -> bool:
    """False when nominative reparse collapses the class (сенну→сенна→сенный)."""
    spos = str(surface_parse.tag.POS or "")
    lpos = str(lemma_parse.tag.POS or "")
    if spos == "NOUN":
        if lpos != "NOUN":
            return False
        if surface_parse.tag.gender and lemma_parse.tag.gender:
            return surface_parse.tag.gender == lemma_parse.tag.gender
        return True
    if spos in {"VERB", "INFN"}:
        return lpos in {"VERB", "INFN"}
    if spos in {"ADJF", "ADJS"}:
        return lpos in {"ADJF", "ADJS"}
    return spos == lpos


def _lemma_parse_for(parse: Any) -> Any | None:
    lemma = normalize_word(parse.normal_form).lower()
    if not lemma:
        return None
    return choose_parse(lemma, match=parse, prefer_known=True)


def _lexeme_anchor_parse(parse: Any) -> Any:
    """Prefer nominative parse, but keep surface parse if lemma reparse changes class."""
    lemma_parse = _lemma_parse_for(parse)
    if lemma_parse is None:
        return parse
    if _lemma_parse_preserves_class(parse, lemma_parse):
        return lemma_parse
    return parse


def _find_lexeme_for_surface(find_raw: str) -> tuple[str, list[Any]]:
    find_parse = choose_parse(find_raw, prefer_known=False)
    if find_parse is None:
        return "", []

    find_lemma_parse = _lexeme_anchor_parse(find_parse)
    find_lemma = normalize_word(find_lemma_parse.normal_form).lower() or normalize_word(find_raw).lower()
    lexeme = _lexeme_forms(find_lemma_parse)
    if not lexeme:
        if _should_use_feminine_a_noun(find_raw, find_parse, surface_hint=True):
            find_lemma = (
                _guess_feminine_a_nominative(find_raw)
                or normalize_word(find_raw).lower()
            )
            lexeme = _feminine_a_noun_lexeme(find_lemma)
        elif _looks_like_technical_noun(find_raw) or _should_force_technical_noun(
            find_raw, find_parse, surface_hint=True
        ):
            find_lemma = normalize_word(find_raw).lower()
            lexeme = _technical_noun_lexeme(find_lemma)
    return find_lemma, lexeme


def _hyphen_compound_find_forms(find_raw: str) -> tuple[str, list[str]]:
    """Inflect only the last hyphen segment: черно-белый → черно-белая, not черная-белая."""
    prefix, last = _split_hyphen_compound(find_raw)
    if not prefix or not last:
        return "", []

    find_lemma, lexeme = _find_lexeme_for_surface(last)
    forms: list[str] = []
    seen: set[str] = set()
    for form_parse in lexeme:
        form = form_parse.word.lower().replace("ё", "е")
        if not _CYRILLIC_WORD.match(form):
            continue
        compound = f"{prefix}-{form}"
        if compound in seen:
            continue
        seen.add(compound)
        forms.append(compound)

    surface = normalize_word(find_raw).lower().replace("ё", "е")
    if surface and surface not in seen and _CYRILLIC_COMPOUND.match(surface):
        forms.insert(0, surface)
        seen.add(surface)

    # Keep a nominative-looking headword for grouping (prefix + lemma).
    head = f"{prefix}-{find_lemma}" if find_lemma else surface
    return head, forms


def is_fixed_foreign_replacement(value: str) -> bool:
    """Replacement that should stay fixed while Russian finds are inflected."""
    text = strip_wrapping_quotes(value).strip()
    if not text:
        return False
    if is_single_cyrillic_word(text) or is_cyrillic_compound_word(text):
        return False
    # Prefer Latin brands; also allow short mixed tokens (GPT-4, H2O) without spaces.
    return " " not in text and bool(re.search(r"[A-Za-z]", text))


def _propose_fixed_replacement_pairs(find_raw: str, replacement_raw: str) -> dict[str, Any]:
    """Map every Russian find form onto the same fixed replacement surface."""
    if is_cyrillic_compound_word(find_raw):
        find_lemma, find_forms = _hyphen_compound_find_forms(find_raw)
    else:
        find_lemma, lexeme = _find_lexeme_for_surface(find_raw)
        find_forms = []
        seen: set[str] = set()
        for form_parse in lexeme:
            find_form = form_parse.word.lower().replace("ё", "е")
            if find_form in seen or not _CYRILLIC_WORD.match(find_form):
                continue
            seen.add(find_form)
            find_forms.append(find_form)
        surface_find = normalize_word(find_raw).lower().replace("ё", "е")
        if surface_find and surface_find not in seen and _CYRILLIC_WORD.match(surface_find):
            find_forms.insert(0, surface_find)

    pairs: list[dict[str, str]] = []
    seen_finds: set[str] = set()
    for find_form in find_forms:
        if find_form in seen_finds:
            continue
        seen_finds.add(find_form)
        pairs.append(
            {
                "find": find_form,
                "replacement": replacement_raw,
                "label": f"{find_form} -> {replacement_raw}",
            }
        )

    return {
        "ok": True,
        "pairs": pairs,
        "findLemma": find_lemma,
        "replaceLemma": replacement_raw,
        "engine": "pymorphy3",
    }


def _propose_hyphen_compound_pairs(find_raw: str, replacement_raw: str) -> dict[str, Any]:
    """Inflect last segments of hyphen compounds, keeping shared prefixes intact."""
    find_prefix, find_last = _split_hyphen_compound(find_raw)
    replace_prefix, replace_last = _split_hyphen_compound(replacement_raw)
    if not find_prefix or not find_last:
        return {
            "ok": True,
            "pairs": [],
            "findLemma": "",
            "replaceLemma": "",
            "engine": "pymorphy3",
        }

    # Different stems (алма-ата → алматы): freeze the replacement like a brand/name.
    if not replace_prefix or find_prefix != replace_prefix:
        return _propose_fixed_replacement_pairs(find_raw, replacement_raw)

    replace_lemma, replace_lexeme = _find_lexeme_for_surface(replace_last)
    find_lemma, _ = _find_lexeme_for_surface(find_last)
    if not replace_lexeme:
        return _propose_fixed_replacement_pairs(find_raw, replacement_raw)

    pairs: list[dict[str, str]] = []
    seen: set[str] = set()
    for replace_form_parse in replace_lexeme:
        replace_form = replace_form_parse.word.lower().replace("ё", "е")
        if not _CYRILLIC_WORD.match(replace_form):
            continue
        grams = _inflection_grammemes(replace_form_parse.tag)
        find_form = None
        find_last_parse = choose_parse(find_last, prefer_known=False)
        if find_last_parse is not None and grams:
            find_lemma_parse = _lexeme_anchor_parse(find_last_parse)
            if find_lemma_parse is not None:
                inflected = find_lemma_parse.inflect(grams)
                if inflected is not None:
                    find_form = inflected.word.lower().replace("ё", "е")
        if not find_form:
            find_form = map_by_analogy(
                find_lemma or find_last,
                replace_lemma or replace_last,
                replace_form,
            )
        if not find_form or not _CYRILLIC_WORD.match(find_form):
            continue
        find_compound = f"{find_prefix}-{find_form}"
        replace_compound = preserve_case(replacement_raw, f"{replace_prefix}-{replace_form}")
        _append_pair(pairs, seen, find_compound, replace_compound)

    surface_find = normalize_word(find_raw).lower().replace("ё", "е")
    surface_replace = preserve_case(replacement_raw, normalize_word(replacement_raw).lower())
    if surface_find and surface_find not in seen:
        prepend: list[dict[str, str]] = []
        prepend_seen: set[str] = set()
        _append_pair(prepend, prepend_seen, surface_find, surface_replace)
        if prepend:
            seen.add(surface_find)
            pairs = prepend + pairs

    return {
        "ok": True,
        "pairs": pairs,
        "findLemma": f"{find_prefix}-{find_lemma}" if find_lemma else surface_find,
        "replaceLemma": preserve_case(
            replacement_raw,
            f"{replace_prefix}-{replace_lemma}" if replace_lemma else normalize_word(replacement_raw).lower(),
        ),
        "engine": "pymorphy3",
    }


def propose_word_forms(find: str, replacement: str) -> dict[str, Any]:
    # Find/replace UI often wraps the target in quotes («Глюконил» / "Глюконил").
    # Morphology needs the bare lemma; the dialog re-applies wrapping via wrapLike.
    replacement_input = replacement or ""
    find_raw = strip_wrapping_quotes(find or "")
    replacement_raw = strip_wrapping_quotes(replacement_input)
    surface_hint = _surface_suggests_name_or_term(replacement_input)
    if not is_cyrillic_find_token(find_raw):
        return {
            "ok": True,
            "pairs": [],
            "findLemma": "",
            "replaceLemma": "",
            "engine": "pymorphy3",
        }

    if is_fixed_foreign_replacement(replacement_raw):
        return _propose_fixed_replacement_pairs(find_raw, replacement_raw)

    if is_cyrillic_compound_word(find_raw) or is_cyrillic_compound_word(replacement_raw):
        if is_cyrillic_compound_word(find_raw) and (
            is_cyrillic_compound_word(replacement_raw) or is_single_cyrillic_word(replacement_raw)
        ):
            return _propose_hyphen_compound_pairs(find_raw, replacement_raw)
        return {
            "ok": True,
            "pairs": [],
            "findLemma": "",
            "replaceLemma": "",
            "engine": "pymorphy3",
        }

    if not is_single_cyrillic_word(replacement_raw):
        return {
            "ok": True,
            "pairs": [],
            "findLemma": "",
            "replaceLemma": "",
            "engine": "pymorphy3",
        }

    replace_parse = choose_parse(replacement_raw, prefer_known=True)
    if replace_parse is None:
        return {
            "ok": True,
            "pairs": [],
            "findLemma": "",
            "replaceLemma": "",
            "engine": "pymorphy3",
        }

    force_fem_a = _should_use_feminine_a_noun(
        replacement_raw,
        replace_parse,
        surface_hint=surface_hint,
    )
    force_noun = (not force_fem_a) and _should_force_technical_noun(
        replacement_raw,
        replace_parse,
        surface_hint=surface_hint,
    )
    find_surface_hint = _surface_suggests_name_or_term(find or "")

    if force_fem_a:
        if (
            replace_parse is not None
            and str(replace_parse.tag.POS or "") == "NOUN"
            and "femn" in replace_parse.tag
        ):
            replace_lemma = normalize_word(replace_parse.normal_form).lower()
        else:
            replace_lemma = (
                _guess_feminine_a_nominative(replacement_raw)
                or normalize_word(replacement_raw).lower()
            )
        lexeme = _feminine_a_noun_lexeme(replace_lemma)
        find_parse = choose_parse(find_raw, prefer_known=False)
        force_find_fem_a = _should_use_feminine_a_noun(
            find_raw,
            find_parse,
            surface_hint=find_surface_hint,
        )
        if force_find_fem_a:
            find_lemma = (
                _guess_feminine_a_nominative(find_raw)
                or normalize_word(find_raw).lower()
            )
            find_lemma_parse = None
        else:
            find_lemma = ""
            if find_parse is not None and str(find_parse.tag.POS or "") == "NOUN":
                find_lemma = normalize_word(find_parse.normal_form).lower()
            if not find_lemma:
                mapped = map_by_analogy(find_raw, replacement_raw, replace_lemma)
                find_lemma = mapped or normalize_word(find_raw).lower()
            find_lemma_parse = choose_parse(find_lemma, prefer_known=False)
            if find_lemma_parse is not None and str(find_lemma_parse.tag.POS or "") != "NOUN":
                find_lemma_parse = None
            if find_lemma_parse is not None and _should_use_feminine_a_noun(
                find_lemma, find_lemma_parse, surface_hint=find_surface_hint
            ):
                find_lemma = (
                    _guess_feminine_a_nominative(find_raw)
                    or normalize_word(find_raw).lower()
                )
                find_lemma_parse = None
    elif force_noun:
        replace_lemma = normalize_word(replacement_raw).lower()
        lexeme = _technical_noun_lexeme(replace_lemma)
        find_parse = choose_parse(find_raw, prefer_known=False)
        force_find_noun = _should_force_technical_noun(
            find_raw,
            find_parse,
            surface_hint=find_surface_hint,
        )
        if force_find_noun:
            # Keep the typed find stem (дапоглифсан), not a rewritten Name lemma
            # like дапоглифсана that then sprouts nonsense endings.
            find_lemma = normalize_word(find_raw).lower()
            find_lemma_parse = None
        else:
            find_lemma = ""
            if find_parse is not None and str(find_parse.tag.POS or "") == "NOUN":
                find_lemma = normalize_word(find_parse.normal_form).lower()
            if not find_lemma:
                mapped = map_by_analogy(find_raw, replacement_raw, replace_lemma)
                find_lemma = mapped or normalize_word(find_raw).lower()
            find_lemma_parse = choose_parse(find_lemma, prefer_known=False)
            if find_lemma_parse is not None and str(find_lemma_parse.tag.POS or "") != "NOUN":
                find_lemma_parse = None
            if (
                find_lemma_parse is not None
                and _should_force_technical_noun(find_lemma, find_lemma_parse)
            ):
                find_lemma = normalize_word(find_raw).lower()
                find_lemma_parse = None
    else:
        find_parse = choose_parse(find_raw, match=replace_parse)
        # Keep surface lexeme when nominative reparse collapses class (сенну→сенный).
        nominative_reparse = _lemma_parse_for(replace_parse)
        lemma_collapsed = nominative_reparse is None or not _lemma_parse_preserves_class(
            replace_parse, nominative_reparse
        )
        if (
            str(replace_parse.tag.POS or "") == "NOUN"
            and "femn" in replace_parse.tag
            and lemma_collapsed
            and normalize_word(replace_parse.normal_form).lower().endswith(("а", "я"))
        ):
            # Oblique femn parse is good, but nominative is OOV ADJS — synthesize -а forms.
            replace_lemma = normalize_word(replace_parse.normal_form).lower()
            lexeme = _feminine_a_noun_lexeme(replace_lemma)
            replace_lemma_parse = None
        else:
            replace_lemma_parse = (
                nominative_reparse
                if nominative_reparse is not None and not lemma_collapsed
                else replace_parse
            )
            replace_lemma = normalize_word(replace_lemma_parse.normal_form).lower()
            lexeme = _lexeme_forms(replace_lemma_parse)

        find_lemma = ""
        force_find_noun = _should_force_technical_noun(
            find_raw,
            find_parse,
            surface_hint=find_surface_hint,
        )
        force_find_fem_a = (not force_find_noun) and _should_use_feminine_a_noun(
            find_raw,
            find_parse,
            surface_hint=find_surface_hint,
        )
        if force_find_fem_a:
            find_lemma = (
                _guess_feminine_a_nominative(find_raw)
                or normalize_word(find_raw).lower()
            )
            find_lemma_parse = None
            if not lexeme:
                lexeme = _lexeme_forms(replace_lemma_parse) if replace_lemma_parse else []
        elif force_find_noun:
            find_lemma = normalize_word(find_raw).lower()
            find_lemma_parse = None
            if not lexeme and replace_lemma_parse is not None:
                lexeme = _lexeme_forms(replace_lemma_parse)
        else:
            if find_parse is not None:
                find_lemma = normalize_word(find_parse.normal_form).lower()
                # Weak / incompatible analyses: rebuild lemma by analogy with replace.
                weak = _is_guessed_parse(find_parse)
                incompatible = find_parse.tag.POS != replace_parse.tag.POS
                if weak or incompatible or not find_lemma:
                    mapped = map_by_analogy(find_raw, replacement_raw, replace_lemma)
                    if mapped:
                        find_lemma = mapped

            if not find_lemma:
                mapped = map_by_analogy(find_raw, replacement_raw, replace_lemma)
                find_lemma = mapped or normalize_word(find_raw).lower()

            if replace_lemma_parse is not None:
                find_lemma_parse = choose_parse(
                    find_lemma, match=replace_lemma_parse, prefer_known=False
                )
            else:
                find_lemma_parse = choose_parse(find_lemma, prefer_known=False)
            if find_lemma_parse is None:
                find_lemma_parse = choose_parse(find_lemma)
            if not lexeme and replace_lemma_parse is not None:
                lexeme = _lexeme_forms(replace_lemma_parse)

    # Same lemma:
    # - different surface forms (койки→коек): paradigm is all A→A no-ops; keep typed pair only
    # - same letters with case/quotes change (гликизит→Гликизит): expand paradigm for presentation
    # - exact no-op (делать→делать): expansion yields identities that are filtered out
    if normalize_word(find_lemma).lower() == normalize_word(replace_lemma).lower():
        if normalize_word(find_raw).lower() != normalize_word(replacement_raw).lower():
            return _same_lemma_typed_pairs(find_raw, replacement_raw, find_lemma, replace_lemma)

    pairs: list[dict[str, str]] = []
    seen: set[str] = set()

    for replace_form_parse in lexeme:
        replace_form = replace_form_parse.word.lower().replace("ё", "е")
        find_form = None

        grams = _inflection_grammemes(replace_form_parse.tag)
        if find_lemma_parse is not None and grams:
            inflected = find_lemma_parse.inflect(grams)
            if inflected is not None:
                find_form = inflected.word.lower().replace("ё", "е")

        if not find_form:
            find_form = map_by_analogy(find_lemma, replace_lemma, replace_form)

        if not find_form:
            continue

        find_form = find_form.lower().replace("ё", "е")
        _append_pair(pairs, seen, find_form, preserve_case(replacement_raw, replace_form))

    # Always keep the exact typed find → replacement lemma pair so the base
    # form (without case endings) is available for autocorrect — unless it is a no-op.
    surface_find = normalize_word(find_raw).lower()
    surface_replacement = preserve_case(replacement_raw, replace_lemma)
    if surface_find and surface_find not in seen:
        prepend: list[dict[str, str]] = []
        prepend_seen: set[str] = set()
        _append_pair(prepend, prepend_seen, surface_find, surface_replacement)
        if prepend:
            seen.add(surface_find)
            pairs = prepend + pairs

    return {
        "ok": True,
        "pairs": pairs,
        "findLemma": find_lemma,
        "replaceLemma": preserve_case(replacement_raw, replace_lemma),
        "engine": "pymorphy3",
    }


@lru_cache(maxsize=1)
@lru_cache(maxsize=1)
def _dictionary_analyzer():
    # Older installations still support single-word additions.
    try:
        from rumorph import Analyzer
    except ImportError:
        return None
    return Analyzer()


def _predicted_verb(analyses):
    # A short participle and a finite verb may be the same word (чекаем).
    # Count support for a lemma, not for a particular grammatical reading.
    for entry in analyses:
        if entry.source != "guess" or entry.pos != "VERB" or entry.feats.get("VerbForm") not in {"Fin", "Inf"}:
            continue
        if sum(a.prob for a in analyses if a.pos == "VERB" and a.lemma == entry.lemma) >= 0.9:
            return entry
    return None


def _dictionary_family(word: str) -> tuple[str, list[str]]:
    """Return the headword and full spellings, keeping the user's spelling first."""
    exact = word, [word]
    if not _CYRILLIC_WORD.fullmatch(word) or len(word) < 4 or not (word.islower() or word.istitle()):
        return exact
    analyzer = _dictionary_analyzer()
    if analyzer is None:
        return exact
    entries = [a for a in analyzer.analyze(word) if a.source == "dictionary"]
    if entries:
        if len({(a.lemma, a.pos, a.feats.get("NameType"), a.feats.get("Aspect")) for a in entries}) != 1:
            return exact
        entry = entries[0]
    else:
        # New colloquial verbs are often absent from the published dictionary.
        # Require both the input and its infinitive to lead to the same verb.
        entry = _predicted_verb(analyzer.analyze(word.lower()))
        if not entry:
            return exact
        infinitive = _predicted_verb(analyzer.analyze(entry.lemma))
        if not infinitive or infinitive.lemma != entry.lemma or infinitive.feats.get("VerbForm") != "Inf":
            return exact
        entry = infinitive
    if entry.pos not in {"NOUN", "ADJ", "PROPN", "VERB"}:
        return exact
    if entry.pos == "PROPN" and (
        not word.istitle() or normalize_word(entry.lemma) != normalize_word(word.lower())
        or entry.feats.get("NameType") not in {"Giv", "Geo"}
        or len({a.feats.get("Gender") for a in entries}) > 1
    ):
        return exact
    if entry.pos != "PROPN" and any(a.feats.get("Variant") == "Short" for a in entries):
        return exact

    key = normalize_word(word.lower())
    forms = {key: word}
    matched = False
    for form in entry.forms():
        if form.pos != entry.pos or form.lemma != entry.lemma or form.source != entry.source:
            continue
        if form.labels & {"Erro", "Dist", "Arch"} or (form.source == "dictionary" and "Infr" in form.labels):
            continue
        if entry.pos == "VERB":
            # Avoid hundreds of participles and unrelated reflexive derivatives.
            if form.feats.get("VerbForm") not in {"Inf", "Fin"} or form.feats.get("Voice") != entry.feats.get("Voice"):
                continue
            if form.feats.get("Aspect") != entry.feats.get("Aspect"):
                continue
            if form.word != entry.lemma and (form.labels ^ entry.labels) & {"tran", "intr"}:
                continue
            if entry.source == "guess":
                reverse = _predicted_verb(analyzer.analyze(form.word))
                if not reverse or reverse.lemma != entry.lemma:
                    continue
        elif form.feats.get("Case") not in {"Nom", "Gen", "Dat", "Acc", "Ins", "Loc"}:
            continue
        if entry.pos == "PROPN" and form.feats.get("Number") != "Sing":
            continue
        if form.feats.get("Variant") or form.feats.get("Degree", "Pos") != "Pos":
            continue
        if _CYRILLIC_WORD.fullmatch(form.word) and 4 <= len(form.word) <= 64:
            form_key = normalize_word(form.word.lower())
            matched |= form_key == key
            forms.setdefault(form_key, preserve_case(word, form.word))
    if not matched or len(forms) > 32:
        return exact
    return forms.get(normalize_word(entry.lemma.lower()), word), list(forms.values())


def dictionary_forms(word: str) -> list[str]:
    return _dictionary_family(word)[1]


def dictionary_families(words: list[str]) -> list[list[str]]:
    # One local process for the whole menu. Reconstruct groups from the plain
    # word list so old entries and manual edits need no metadata or migration.
    families = {}
    for word in words:
        head, forms = _dictionary_family(word)
        if len(forms) > 1:
            family = [head] + [form for form in forms if form != head]
            signature = frozenset(normalize_word(form.lower()) for form in forms)
            families.setdefault(signature, family)
    return list(families.values())


def engine_ready() -> bool:
    try:
        _get_morph()
        return True
    except Exception:
        return False


def main(argv: list[str] | None = None) -> int:
    import sys

    args = list(sys.argv[1:] if argv is None else argv)
    if not args or args[0] in {"-h", "--help"}:
        print(
            "Usage:\n"
            "  russian-morph-cli.py propose <find> <replacement>\n"
            "  russian-morph-cli.py dictionary <word>\n"
            "  russian-morph-cli.py dictionary-families < words.json\n"
            "  russian-morph-cli.py similar <find1||find2> <document-path> [limit]\n"
            "  russian-morph-cli.py ready",
            file=sys.stderr,
        )
        return 2

    command = args[0].strip().lower()
    if command == "ready":
        print(json.dumps({"ok": engine_ready(), "engine": "pymorphy3"}, ensure_ascii=False))
        return 0 if engine_ready() else 1

    if command == "dictionary" and len(args) == 2:
        print(json.dumps({"forms": dictionary_forms(args[1])}, ensure_ascii=False))
        return 0

    if command == "dictionary-families" and len(args) == 1:
        words = json.loads(sys.stdin.buffer.read().decode("utf-8"))
        if not isinstance(words, list) or not all(isinstance(w, str) for w in words):
            return 2
        print(json.dumps(dictionary_families(words), ensure_ascii=False))
        return 0

    if command == "similar" and len(args) >= 3:
        try:
            with open(args[2], "r", encoding="utf-8-sig") as document_file:
                document_text = document_file.read()
            limit = int(args[3]) if len(args) >= 4 else 5
            result = suggest_similar_words(args[1].split("||"), document_text, limit)
            print(json.dumps(result, ensure_ascii=False))
            return 0
        except Exception as exc:  # noqa: BLE001 - CLI boundary
            print(json.dumps({"ok": False, "error": str(exc), "candidates": []}, ensure_ascii=False))
            return 1

    if command != "propose" or len(args) < 3:
        print(json.dumps({"ok": False, "error": "invalid arguments", "pairs": []}, ensure_ascii=False))
        return 2

    try:
        result = propose_word_forms(args[1], args[2])
        print(json.dumps(result, ensure_ascii=False))
        return 0
    except Exception as exc:  # noqa: BLE001 - CLI boundary
        print(json.dumps({"ok": False, "error": str(exc), "pairs": []}, ensure_ascii=False))
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
