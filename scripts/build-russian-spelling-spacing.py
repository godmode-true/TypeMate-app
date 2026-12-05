"""Build offline Russian spacing and spelling frequencies from OpenCorpora and Tatoeba."""

import argparse
import bz2
from collections import Counter
import gzip
import hashlib
import json
from pathlib import Path
import re

import pymorphy3


OUTPUT = Path(__file__).resolve().parents[1] / "vscode-extension/typemate-vscode/dictionaries/ru-spacing.bin"
RUSSIAN = re.compile(r"[а-яё]{1,32}")
TOKEN = re.compile(r"\w+(?:[-‐‑]\w+)*")
FUNCTION_PARTS = {"PREP", "CONJ", "PRCL", "NPRO", "ADVB", "INTJ", "PRED"}
VERB_PARTS = {"VERB", "INFN", "GRND"}
POSSIBLY_FUSED_WITH_NE = {"NOUN", "ADJF", "ADJS", "COMP", "PRTF", "PRTS"}
NEGATION = "не"
INCOMPLETE_ACTION_PREFIX = "недо"
VERB, OTHER, FUNCTION, QUALITY, POSSIBLY_FUSED = (1, 2, 4, 8, 16)
MIN_PAIR_COUNT = 8
MIN_FUNCTION_COUNT = 100
SUPPORT_RATIO = 4
MIN_SPELLING_FREQUENCY = 3


def normalize(word):
    return word.lower().replace("ё", "е")


def read_morphology(dictionary):
    forms = {}
    tag_flags = {}
    for word, tag, *_ in dictionary.iter_known_words():
        if RUSSIAN.fullmatch(word) is None:
            continue
        if tag not in tag_flags:
            pos = tag.POS
            flags = VERB if pos in VERB_PARTS else OTHER
            if pos in FUNCTION_PARTS:
                flags |= FUNCTION
            if pos == "ADJF" and "Qual" in tag.grammemes:
                flags |= QUALITY
            if pos in POSSIBLY_FUSED_WITH_NE:
                flags |= POSSIBLY_FUSED
            tag_flags[tag] = flags
        key = normalize(word)
        forms[key] = forms.get(key, 0) | tag_flags[tag]
    return forms


def count_corpus(archive, forms):
    words, pairs = Counter(), Counter()
    sentences = 0
    with bz2.open(archive, "rt", encoding="utf-8") as source:
        for row in source:
            _, language, sentence = row.rstrip("\r\n").split("\t", 2)
            if language != "rus":
                continue
            sentences += 1
            previous, previous_end = "", 0
            for match in TOKEN.finditer(sentence):
                word = normalize(match[0])
                if not RUSSIAN.fullmatch(word):
                    previous = ""
                    continue
                words[word] += 1
                if (previous and 5 <= len(previous) + len(word) <= 32
                        and forms.get(previous, 0) and forms.get(word, 0)
                        and ((len(previous) <= 5 and forms[previous] & FUNCTION)
                             or (len(word) <= 5 and forms[word] & FUNCTION))
                        and sentence[previous_end:match.start()].isspace()):
                    pairs[previous, word] += 1
                previous, previous_end = word, match.end()
    if not sentences:
        raise ValueError("The Tatoeba archive contains no Russian sentences")
    return words, pairs, sentences


def collect_splits(forms, words, pairs):
    options = {}
    for (left, right), count in pairs.items():
        joined = left + right
        if (joined in forms
                or left == NEGATION and (joined.startswith(INCOMPLETE_ACTION_PREFIX) or forms[right] & POSSIBLY_FUSED)):
            continue
        options.setdefault(joined, []).append((count, len(left)))

    splits = {}
    for joined, candidates in options.items():
        candidates.sort(reverse=True)
        count, offset = candidates[0]
        left, right = joined[:offset], joined[offset:]
        competing = candidates[1][0] if len(candidates) > 1 else 0
        has_frequent_function_word = any(
            len(part) <= 5 and forms[part] & FUNCTION and words[part] >= MIN_FUNCTION_COUNT
            for part in (left, right)
        )
        if has_frequent_function_word and count >= max(MIN_PAIR_COUNT, SUPPORT_RATIO * max(competing, words[joined])):
            splits[joined] = offset

    # Attested, unambiguously verbal forms allow a split even for unseen pairs.
    # Preserve words attested whole and productive formations with недо-.
    for word in words:
        joined = NEGATION + word
        if (5 <= len(joined) <= 32 and forms.get(word) == VERB and joined not in forms
                and not joined.startswith(INCOMPLETE_ACTION_PREFIX) and not words[joined]):
            splits.setdefault(joined, len(NEGATION))
    return splits


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path, help="Russian Tatoeba sentences TSV compressed with bzip2")
    parser.add_argument("--output", type=Path, default=OUTPUT)
    args = parser.parse_args()

    dictionary = pymorphy3.MorphAnalyzer(lang="ru").dictionary
    forms = read_morphology(dictionary)
    words, pairs, sentences = count_corpus(args.archive, forms)
    splits = collect_splits(forms, words, pairs)
    qualities = sorted(word for word, flags in forms.items() if flags & QUALITY and len(word) <= 30)
    with args.archive.open("rb") as source:
        corpus_hash = hashlib.file_digest(source, "sha256").hexdigest()
    data = {
        "version": 1,
        "openCorporaRevision": dictionary.meta["source_revision"],
        "tatoebaSha256": corpus_hash,
        "sentences": sentences,
        "qualitativeAdjectives": " ".join(qualities),
        "splits": {word: splits[word] for word in sorted(splits)},
        "frequencies": {
            word: words[word].bit_length()
            for word in sorted(words)
            if len(word) >= 2 and words[word] >= MIN_SPELLING_FREQUENCY
        },
    }
    encoded = json.dumps(data, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
    args.output.write_bytes(gzip.compress(encoded, mtime=0))
    print(f"{args.output.name}: {len(splits):,} splits, {len(qualities):,} adjective forms, {sentences:,} sentences")


if __name__ == "__main__":
    main()
