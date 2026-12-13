#!/usr/bin/env python3
"""Shared Russian text correction helpers for TypeMate Sage."""

from __future__ import annotations

import difflib
import os
import re
from functools import lru_cache
from pathlib import Path
from typing import Any

DEFAULT_MODEL_ID = "ai-forever/sage-fredt5-distilled-95m"
SAGE_V11_TOKENIZER_ID = "ai-forever/FRED-T5-1.7B"
SAGE_V11_INPUT_PREFIX = "<LM>"
MAX_SUGGESTIONS = 6
MIN_CHECK_TEXT_CHARS = 12
MIN_CHECK_WORDS = 2
MIN_SINGLE_WORD_CHECK_CHARS = 20
WORD_FORMS_FILE_NAME = "russian_word_forms.txt"
MIN_DICT_WORD_CHARS = 4
MAX_NEW_TOKENS = 160
MAX_INPUT_TOKENS = MAX_NEW_TOKENS - 8
# Limit the T5 projection to ~150 MiB of float32 logits (50k tokens per position).
MAX_BATCH_TOKENS = 768


def normalize_text(text: str) -> str:
    return re.sub(r"\s+", " ", (text or "").replace("\r\n", "\n").replace("\r", "\n")).strip()


def token_count(text: str) -> int:
    return len([part for part in re.split(r"\s+", normalize_text(text)) if part])


def should_check_text(text: str) -> bool:
    normalized = normalize_text(text)
    if len(normalized) < MIN_CHECK_TEXT_CHARS:
        return False
    words = token_count(normalized)
    if words < MIN_CHECK_WORDS and len(normalized) < MIN_SINGLE_WORD_CHECK_CHARS:
        return False
    return bool(re.search(r"[А-Яа-яЁё]", normalized))


_word_forms_cache: dict[str, str] | None = None


def _resolve_word_forms_path() -> Path | None:
    here = Path(__file__).resolve().parent
    candidates = [
        here / WORD_FORMS_FILE_NAME,
        here.parent / WORD_FORMS_FILE_NAME,
        here.parent / "resources" / WORD_FORMS_FILE_NAME,
    ]
    for candidate in candidates:
        if candidate.exists():
            return candidate
    return None


def _load_word_forms() -> dict[str, str]:
    global _word_forms_cache
    if _word_forms_cache is not None:
        return _word_forms_cache

    buckets: dict[str, str] = {}
    path = _resolve_word_forms_path()
    if path is not None:
        try:
            with path.open(encoding="utf-8") as handle:
                for raw in handle:
                    if not raw or raw[0] == "#":
                        continue
                    line = raw.rstrip("\r\n")
                    if "\t" not in line:
                        continue
                    prefix, rest = line.split("\t", 1)
                    if not rest.startswith("|"):
                        rest = "|" + rest
                    if not rest.endswith("|"):
                        rest = rest + "|"
                    buckets[prefix] = rest
        except OSError:
            buckets = {}
    _word_forms_cache = buckets
    return buckets


def _normalize_dict_word(word: str) -> str:
    return "".join(char for char in (word or "").lower().replace("ё", "е") if char.isalpha())


def word_known(word: str) -> bool:
    norm = _normalize_dict_word(word)
    if len(norm) < MIN_DICT_WORD_CHARS:
        return False
    buckets = _load_word_forms()
    if not buckets:
        return False
    rest = buckets.get(norm[:3])
    if not rest:
        return False
    return ("|" + norm[3:] + "|") in rest


def words_known(words: list[str]) -> list[bool]:
    return [word_known(word) for word in (words or [])]


def acceptance_limits(original: str) -> tuple[int, int]:
    words = token_count(original)
    length = len(original)
    if length <= 24 or words <= 3:
        return max(2, min(3, max(1, words))), max(24, int(length * 0.45))
    if length <= 120:
        return max(4, min(8, words // 2 + 1)), max(64, int(length * 0.5))
    return max(6, min(12, words // 2 + 2)), max(96, int(length * 0.55))


def _normalize_yo(value: str) -> str:
    return (value or "").lower().replace("ё", "е")


def _word_letters(value: str) -> str:
    return "".join(char for char in value or "" if char.isalpha())


def word_similarity_ratio(left: str, right: str) -> float:
    left_n = _normalize_yo(_word_letters(left))
    right_n = _normalize_yo(_word_letters(right))
    if not left_n or not right_n:
        return 0.0
    if left_n == right_n:
        return 1.0
    return difflib.SequenceMatcher(None, left_n, right_n).ratio()


def word_edit_distance(left: str, right: str) -> int:
    left_n = _normalize_yo(_word_letters(left))
    right_n = _normalize_yo(_word_letters(right))
    if left_n == right_n:
        return 0
    if not left_n:
        return len(right_n)
    if not right_n:
        return len(left_n)

    previous = list(range(len(right_n) + 1))
    for left_index, left_char in enumerate(left_n, start=1):
        current = [left_index]
        for right_index, right_char in enumerate(right_n, start=1):
            substitution_cost = 0 if left_char == right_char else 1
            current.append(
                min(
                    previous[right_index] + 1,
                    current[right_index - 1] + 1,
                    previous[right_index - 1] + substitution_cost,
                )
            )
        previous = current
    return previous[-1]


def is_plausible_spelling_distance(fragment: str, replacement: str) -> bool:
    left = _normalize_yo(_word_letters(fragment))
    right = _normalize_yo(_word_letters(replacement))
    if not left or not right:
        return False
    if left == right:
        return True
    max_len = max(len(left), len(right))
    max_distance = 2 if max_len <= 7 else max(2, int(max_len * 0.28))
    return word_edit_distance(left, right) <= max_distance


def classify_correction_category(fragment: str, replacement: str) -> str:
    frag = fragment or ""
    repl = replacement or ""
    frag_letters = _word_letters(frag)
    repl_letters = _word_letters(repl)

    if not frag_letters and not repl_letters:
        return "punctuation"
    if not frag_letters or not repl_letters:
        stripped_frag = frag.strip()
        stripped_repl = repl.strip()
        if (stripped_frag and not frag_letters) or (stripped_repl and not repl_letters):
            return "punctuation"
        return "spelling"

    left = _normalize_yo(frag_letters)
    right = _normalize_yo(repl_letters)
    if left == right:
        if len(extract_word_spans(frag)) != len(extract_word_spans(repl)):
            return "spelling"
        return "punctuation"

    ratio = difflib.SequenceMatcher(None, left, right).ratio()
    prefix = 0
    for index, (left_char, right_char) in enumerate(zip(left, right)):
        if left_char != right_char:
            break
        prefix = index + 1

    if prefix >= 3 and ratio >= 0.55 and abs(len(left) - len(right)) <= 4:
        return "agreement"
    return "spelling"


WORD_SPAN_PATTERN = re.compile(r"[А-Яа-яЁё][А-Яа-яЁё-]*")
PUNCTUATION_CHARS_PATTERN = re.compile(r"^[\s.,;:!?…«»“”\"'()[\]{}\-–—]+$")
SUBORDINATE_COMMA_CONNECTORS = {
    "будто",
    "где",
    "если",
    "зачем",
    "как",
    "какая",
    "какие",
    "каким",
    "какими",
    "каких",
    "какого",
    "какое",
    "какой",
    "когда",
    "которое",
    "которого",
    "которой",
    "котором",
    "которому",
    "которую",
    "которые",
    "который",
    "которым",
    "которыми",
    "которых",
    "куда",
    "откуда",
    "пока",
    "почему",
    "словно",
    "что",
    "чтобы",
}

COMPOUND_CONJUNCTION_PREFIXES_BEFORE_CHTO = {
    "потому",
    "затем",
    "так",
    "мало",
    "лишь",
    "только",
    "оттого",
}

LEFT_BLOCK_BEFORE_KAK = {
    "же",
    "такой",
    "такая",
    "такое",
    "такие",
    "таким",
    "такими",
    "таких",
    "такого",
    "такому",
    "такую",
    "столь",
    "настолько",
    "почти",
    "именно",
    "прямо",
    "просто",
    "так",
}

CLAUSE_STARTERS_AFTER_KAK = {
    "я",
    "ты",
    "он",
    "она",
    "оно",
    "мы",
    "вы",
    "они",
    "это",
    "кто",
    "что",
    "где",
    "куда",
    "откуда",
    "когда",
    "если",
    "чтобы",
}

WEAK_LEFT_BEFORE_SUBORDINATE = {
    "а",
    "и",
    "но",
    "да",
    "ну",
    "вот",
    "там",
    "тут",
    "здесь",
    "еще",
    "ещё",
    "уже",
    "сейчас",
    "просто",
    "только",
    "лишь",
    "даже",
    "тоже",
    "также",
}

# Spoken-transcript false positives: "запугаешь когда", "скажешь если"...
VERBISH_LEFT_BEFORE_SUBORDINATE_ENDINGS = (
    "ешь",
    "ёшь",
    "ишь",
    "ете",
    "ите",
    "аем",
    "яем",
    "уем",
    "юем",
    "ал",
    "ала",
    "али",
    "ял",
    "яла",
    "яли",
    "ыл",
    "ыла",
    "ыли",
    "ил",
    "ила",
    "или",
    "ул",
    "ула",
    "ули",
    "ют",
    "ут",
    "ат",
    "ят",
    "ет",
    "ит",
    "алсь",
    "ялось",
)


def extract_word_spans(text: str) -> list[dict[str, Any]]:
    return [
        {"text": match.group(0), "start": match.start(), "end": match.end()}
        for match in WORD_SPAN_PATTERN.finditer(text or "")
    ]


def normalize_word_token(text: str) -> str:
    return _normalize_yo(_word_letters(text))


def is_infinitive_like_word(text: str) -> bool:
    word = normalize_word_token(text)
    return len(word) >= 4 and (word.endswith("ть") or word.endswith("ти") or word.endswith("чь"))


def is_adverbial_participle_like_word(text: str) -> bool:
    word = normalize_word_token(text)
    if len(word) < 5:
        return False
    return (
        word.endswith("вши")
        or word.endswith("вшись")
        or word.endswith("аясь")
        or word.endswith("яясь")
        or word.endswith("учи")
        or word.endswith("ючи")
    )


def is_safe_comma_insertion(
    left_word: dict[str, Any],
    right_word: dict[str, Any],
    following_word: dict[str, Any] | None = None,
) -> bool:
    right = normalize_word_token(str(right_word.get("text", "")))
    if right not in SUBORDINATE_COMMA_CONNECTORS:
        return False
    left = normalize_word_token(str(left_word.get("text", "")))
    if right == "что" and left in COMPOUND_CONJUNCTION_PREFIXES_BEFORE_CHTO:
        return False
    if right == "как":
        if left in LEFT_BLOCK_BEFORE_KAK:
            return False
        follow = normalize_word_token(str((following_word or {}).get("text", "")))
        if follow not in CLAUSE_STARTERS_AFTER_KAK:
            return False
    if right in {"если", "когда", "пока", "где", "куда", "откуда"} and left in WEAK_LEFT_BEFORE_SUBORDINATE:
        return False
    if right in {"если", "когда", "пока"} and left.endswith(VERBISH_LEFT_BEFORE_SUBORDINATE_ENDINGS):
        # Interview transcripts rarely need the formal comma after a finite verb.
        return False
    return True


def is_safe_comma_deletion(left_word: dict[str, Any], right_word: dict[str, Any]) -> bool:
    del left_word
    right = str(right_word.get("text", ""))
    return is_infinitive_like_word(right) or is_adverbial_participle_like_word(right)


def word_sequence_opcodes(left_words: list[dict[str, Any]], right_words: list[dict[str, Any]]) -> list[tuple[str, int, int, int, int]]:
    left = [normalize_word_token(str(word["text"])) for word in left_words]
    right = [normalize_word_token(str(word["text"])) for word in right_words]
    return difflib.SequenceMatcher(None, left, right).get_opcodes()


def is_capitalization_only_change(fragment: str, replacement: str) -> bool:
    frag = (fragment or "").strip()
    repl = (replacement or "").strip()
    return bool(frag) and bool(repl) and frag.lower() == repl.lower()


def is_safe_word_suggestion(fragment: str, replacement: str) -> bool:
    frag = (fragment or "").strip()
    repl = (replacement or "").strip()
    if not frag or not repl:
        return False
    if is_capitalization_only_change(frag, repl):
        return False
    category = classify_correction_category(frag, repl)
    if category == "punctuation":
        return False

    frag_words = extract_word_spans(frag)
    repl_words = extract_word_spans(repl)
    if len(frag_words) == 1 and len(repl_words) == 1:
        frag_word = str(frag_words[0]["text"])
        repl_word = str(repl_words[0]["text"])
        if category != "agreement" and min(len(normalize_word_token(frag_word)), len(normalize_word_token(repl_word))) <= 2:
            return False
        frag_known = word_known(frag_word)
        repl_known = word_known(repl_word)
        # Never "fix" a dictionary word into a non-word (талонная→талочная).
        if frag_known and not repl_known:
            return False
        # Spelling: skip known↔known semantic swaps and any rewrite of a known word.
        if category == "spelling" and frag_known:
            return False

    if category == "spelling" and not is_plausible_spelling_distance(frag, repl):
        return False

    min_ratio = 0.58 if category == "agreement" else 0.72
    return word_similarity_ratio(frag, repl) >= min_ratio


def apply_suggestions(original: str, suggestions: list[dict[str, Any]] | None) -> str:
    text = original or ""
    if not suggestions:
        return text

    ordered = sorted(
        suggestions,
        key=lambda item: (int(item.get("start", 0)), int(item.get("end", 0))),
        reverse=True,
    )
    for item in ordered:
        try:
            start = int(item.get("start", -1))
            end = int(item.get("end", -1))
        except (TypeError, ValueError):
            continue
        if start < 0 or end < start or end > len(text):
            continue
        fragment = str(item.get("fragment", ""))
        if fragment and text[start:end] != fragment:
            continue
        replacement = str(item.get("replacement", ""))
        text = text[:start] + replacement + text[end:]
    return text


@lru_cache(maxsize=1)
def _protected_names(terms_path: Path, accepted_path: Path | None, revision: tuple) -> re.Pattern | None:
    names = set()
    for path in (terms_path, accepted_path):
        if path is None:
            continue
        try:
            rows = path.read_text("utf-8-sig").splitlines()
        except (OSError, UnicodeError):
            continue
        for row in rows:
            if not row.strip() or row.lstrip().startswith(("#", ";")):
                continue
            parts = row.split("|") if path == terms_path else re.split("[,;]", row)
            names.update(part.strip() for part in parts if len(part.strip()) >= 3)
    if not names:
        return None
    terms = "|".join(re.escape(name) for name in sorted(names, key=lambda name: (-len(name), name)))
    return re.compile(r"(?<!\w)(?:" + terms + r")(?!\w)", re.I)


def _protected_ranges(text: str) -> list[tuple[int, int]]:
    root = Path(__file__).resolve().parent.parent
    terms = root / "typemate-kz-terms.txt"
    if not terms.is_file():
        terms = root / "vscode-extension" / "typemate-vscode" / "dictionaries" / terms.name
    appdata = os.environ.get("APPDATA")
    personal = Path(appdata) / "TypeMate" / "accepted_words.txt" if appdata else None
    revision = []
    for path in (terms, personal):
        try:
            stat = path.stat() if path else None
        except OSError:
            stat = None
        revision.append((stat.st_mtime_ns, stat.st_size) if stat else None)
    pattern = _protected_names(terms, personal, tuple(revision))
    return [match.span() for match in pattern.finditer(text)] if pattern else []


def build_word_suggestions(original: str, corrected: str, max_suggestions: int) -> list[dict[str, Any]]:
    left_words = extract_word_spans(original)
    right_words = extract_word_spans(corrected)
    if not left_words or not right_words:
        return []

    suggestions: list[dict[str, Any]] = []
    protected = _protected_ranges(original)
    for tag, i1, i2, j1, j2 in word_sequence_opcodes(left_words, right_words):
        if tag == "equal" or len(suggestions) >= max_suggestions:
            continue
        left_slice = left_words[i1:i2]
        right_slice = right_words[j1:j2]
        if not left_slice or not right_slice:
            continue
        start, end = int(left_slice[0]["start"]), int(left_slice[-1]["end"])
        if any(start < right and end > left for left, right in protected):
            continue
        fragment = original[start:end]
        replacement = corrected[int(right_slice[0]["start"]) : int(right_slice[-1]["end"])]
        if not is_safe_word_suggestion(fragment, replacement):
            continue
        category = classify_correction_category(fragment, replacement)
        # Multi-letter growth can turn an unfamiliar name into a different word.
        if category == "spelling" and len(left_slice) == len(right_slice) == 1 and len(replacement) > len(fragment) + 1:
            continue
        suggestions.append(
            {
                "start": int(left_slice[0]["start"]),
                "end": int(left_slice[-1]["end"]),
                "replacement": replacement,
                "label": replacement,
                "fragment": fragment,
                "tag": tag,
                "category": category,
            }
        )
    return suggestions


def build_punctuation_suggestions(original: str, corrected: str, max_suggestions: int) -> list[dict[str, Any]]:
    left_words = extract_word_spans(original)
    right_words = extract_word_spans(corrected)
    if len(left_words) < 2 or len(right_words) < 2:
        return []

    aligned: list[tuple[dict[str, Any], dict[str, Any]]] = []
    for tag, i1, i2, j1, j2 in word_sequence_opcodes(left_words, right_words):
        if tag != "equal":
            continue
        count = min(i2 - i1, j2 - j1)
        for offset in range(count):
            aligned.append((left_words[i1 + offset], right_words[j1 + offset]))

    suggestions: list[dict[str, Any]] = []
    for index in range(len(aligned) - 1):
        if len(suggestions) >= max_suggestions:
            break
        left_prev, right_prev = aligned[index]
        left_next, right_next = aligned[index + 1]
        following = aligned[index + 2][0] if index + 2 < len(aligned) else None
        sep_original = original[int(left_prev["end"]) : int(left_next["start"])]
        sep_corrected = corrected[int(right_prev["end"]) : int(right_next["start"])]
        if sep_original == sep_corrected:
            continue
        if not PUNCTUATION_CHARS_PATTERN.fullmatch(sep_original) or not PUNCTUATION_CHARS_PATTERN.fullmatch(sep_corrected):
            continue
        original_punct = re.sub(r"\s+", "", sep_original)
        corrected_punct = re.sub(r"\s+", "", sep_corrected)
        if original_punct == "" and corrected_punct == ",":
            if not is_safe_comma_insertion(left_prev, left_next, following):
                continue
            fragment = str(left_prev["text"])
            suggestions.append(
                {
                    "start": int(left_prev["start"]),
                    "end": int(left_prev["end"]),
                    "replacement": f"{fragment},",
                    "label": f"{fragment},",
                    "fragment": fragment,
                    "tag": "replace",
                    "category": "punctuation",
                }
            )
        elif original_punct == "," and corrected_punct == "":
            if not is_safe_comma_deletion(left_prev, left_next):
                continue
            comma_offset = sep_original.find(",")
            start = int(left_prev["end"]) + (comma_offset if comma_offset >= 0 else 0)
            suggestions.append(
                {
                    "start": start,
                    "end": start + 1,
                    "replacement": "",
                    "label": "удалить",
                    "fragment": ",",
                    "tag": "delete",
                    "category": "punctuation",
                }
            )
    return suggestions


def build_suggestions(original: str, corrected: str, max_suggestions: int = MAX_SUGGESTIONS) -> list[dict[str, Any]]:
    original = original or ""
    corrected = corrected or ""
    if original == corrected:
        return []
    suggestions = build_word_suggestions(original, corrected, max_suggestions)
    if len(suggestions) < max_suggestions:
        suggestions.extend(build_punctuation_suggestions(original, corrected, max_suggestions - len(suggestions)))
    return suggestions[:max_suggestions]


def trim_accepted_suggestions(original: str, suggestions: list[dict[str, Any]]) -> list[dict[str, Any]]:
    max_suggestions, max_changed_chars = acceptance_limits(original)
    kept: list[dict[str, Any]] = []
    changed_chars = 0
    for item in suggestions or []:
        if len(kept) >= max_suggestions:
            break
        cost = max(0, int(item.get("end", 0)) - int(item.get("start", 0))) + len(str(item.get("replacement", "")))
        if changed_chars + cost > max_changed_chars:
            continue
        kept.append(item)
        changed_chars += cost
    return kept


def correction_payload(original: str, corrected: str) -> dict[str, Any]:
    original = original or ""
    corrected = corrected or ""
    changed = bool(corrected.strip()) and normalize_text(original) != normalize_text(corrected)
    raw_suggestions = build_suggestions(original, corrected) if changed else []
    suggestions = trim_accepted_suggestions(original, raw_suggestions) if changed else []
    # Safe word-level suggestions are the source of truth for the editor. Keep them
    # even when the full-sentence rewrite is too noisy to accept wholesale.
    accepted = bool(suggestions)
    # Pipeline auto-replace matches VS Code: apply the same safe suggestion spans
    # the editor surfaces, never a wholesale sentence rewrite.
    applied = apply_suggestions(original, suggestions) if suggestions else original
    auto_applied = bool(suggestions) and normalize_text(applied) != normalize_text(original)
    return {
        "original": original,
        "corrected": corrected if changed else original,
        "accepted": accepted,
        "changed": changed,
        "suggestions": suggestions,
        "applied": applied,
        "auto_applied": auto_applied,
    }


# Appended only when the model over-rewrites a short phrase and yields no safe
# suggestions. A light continuation often keeps spelling fixes conservative.
STABILIZER_SUFFIX = " Продолжай."


def _strip_stabilizer_suffix(text: str, suffix: str = STABILIZER_SUFFIX) -> str:
    normalized = normalize_text(text)
    suffix_n = normalize_text(suffix)
    if not suffix_n:
        return normalized
    if normalized.endswith(suffix_n):
        return normalize_text(normalized[: -len(suffix_n)])
    return normalized


def _suggestions_within_span(suggestions: list[dict[str, Any]] | None, end: int) -> list[dict[str, Any]]:
    kept: list[dict[str, Any]] = []
    limit = max(0, int(end))
    for item in suggestions or []:
        try:
            start = int(item.get("start", 0))
            stop = int(item.get("end", 0))
        except (TypeError, ValueError):
            continue
        if start < 0 or stop > limit or start >= stop:
            continue
        kept.append(item)
    return kept


def _stabilize_rejected_correction(original: str, corrected: str) -> dict[str, Any] | None:
    """Discard suggestions touching the temporary continuation."""
    payload = correction_payload(original + STABILIZER_SUFFIX, corrected)
    suggestions = _suggestions_within_span(payload.get("suggestions"), len(original))
    if not suggestions:
        return None
    stripped = _strip_stabilizer_suffix(str(payload.get("corrected") or ""))
    applied = apply_suggestions(original, suggestions)
    return {
        "original": original,
        "corrected": stripped or original,
        "accepted": True,
        "changed": True,
        "suggestions": suggestions,
        "applied": applied,
        "auto_applied": bool(suggestions) and normalize_text(applied) != normalize_text(original),
        "ok": True,
        "stabilized": True,
    }


def is_sage_v11_model(model_id: str) -> bool:
    return "sage-v1.1" in str(model_id or "").strip().lower()


def resolve_device(requested: str) -> str:
    if requested and requested != "auto":
        return requested
    import torch

    return "cuda" if torch.cuda.is_available() else "cpu"


def resolve_thread_count(requested: str) -> int:
    value = str(requested or "auto").strip().lower()
    cpu_count = os.cpu_count() or 1
    if value in {"all", "max"}:
        return cpu_count
    if value.isdecimal():
        return max(1, min(cpu_count, int(value)))
    # The small T5 decoder is memory-bound. Extra workers compete with the editor.
    reserve = 2 if cpu_count >= 8 else 1
    return max(1, min(4, cpu_count - reserve))


def _configure_torch_threads() -> None:
    import torch

    threads = resolve_thread_count(os.environ.get("TYPEMATE_SAGE_THREADS", "auto"))
    torch.set_num_threads(threads)
    try:
        torch.set_num_interop_threads(max(1, min(2, threads // 2 or 1)))
    except RuntimeError:
        # PyTorch allows inter-op configuration only before the first parallel work.
        pass


def _load_pretrained(factory, name: str):
    # Avoid remote revision checks on every manual scan of an installed model.
    try:
        return factory.from_pretrained(name, local_files_only=True)
    except OSError:
        return factory.from_pretrained(name)


def load_sage_model(model_id: str):
    _configure_torch_threads()
    from transformers import AutoModelForSeq2SeqLM, AutoTokenizer

    tokenizer = _load_pretrained(AutoTokenizer, SAGE_V11_TOKENIZER_ID if is_sage_v11_model(model_id) else model_id)
    model = _load_pretrained(AutoModelForSeq2SeqLM, model_id)
    model.eval()
    return tokenizer, model


def should_use_cuda_bfloat16(device: str, model_id: str) -> bool:
    return "cuda" in str(device or "").lower() and is_sage_v11_model(model_id)


def prepare_sage_model_for_device(model, device: str, model_id: str):
    target_device = str(device or "cpu")
    if target_device == "cpu":
        model.eval()
        return model

    if should_use_cuda_bfloat16(target_device, model_id):
        import torch

        if torch.cuda.is_available() and torch.cuda.is_bf16_supported():
            model = model.to(device=target_device, dtype=torch.bfloat16)
        else:
            model = model.to(target_device)
    else:
        model = model.to(target_device)
    model.eval()
    return model


def _is_out_of_memory_error(error: BaseException) -> bool:
    message = str(error).lower()
    return "out of memory" in message or "cuda error: out" in message


def _clear_torch_device_cache(device: str) -> None:
    try:
        import torch

        if "cuda" in str(device or "").lower() and torch.cuda.is_available():
            torch.cuda.empty_cache()
    except Exception:
        pass


def _verify_draft(draft: list[int], predicted: list[int], eos: int, limit: int) -> tuple[list[int], bool]:
    """A causal decoder verifies the matching prefix and the first new token only."""
    for offset, token in enumerate(predicted):
        if token == eos:
            return predicted[:offset], True
        if offset + 1 == limit:
            return predicted, True
        if offset == len(draft) or token != draft[offset]:
            # Rejoin the original after a replacement/deletion, or try an insertion.
            # This suffix is just a guess. The next pass must verify every token.
            try:
                resume = draft.index(token, offset + 1, offset + 8) + 1
            except ValueError:
                resume = offset
            return predicted[:offset + 1] + draft[resume:], False
    return predicted, False


def _guided_decode(model, inputs, drafts: list[list[int]], max_new_tokens: int) -> list[list[int]]:
    """Input-guided greedy decoding for Sage. Keep the encoder output across passes."""
    import torch
    from transformers.modeling_outputs import BaseModelOutput

    device = inputs["input_ids"].device
    mask = inputs["attention_mask"]
    encoded = model.get_encoder()(**inputs).last_hidden_state
    start = model.config.decoder_start_token_id
    eos = model.config.eos_token_id
    active = list(range(len(drafts)))
    for _ in range(8):
        # Include a prediction for EOS after the longest draft. Right padding
        # cannot influence earlier predictions under causal self-attention.
        width = min(max_new_tokens, 1 + max(len(drafts[i]) for i in active))
        decoder = [[start] + drafts[i][:width - 1] + [eos] * (width - 1 - len(drafts[i])) for i in active]
        indices = torch.tensor(active, device=device)
        predictions = model(
            encoder_outputs=(encoded.index_select(0, indices),),
            attention_mask=mask.index_select(0, indices),
            decoder_input_ids=torch.tensor(decoder, device=device),
            use_cache=False,
        ).logits.argmax(-1).tolist()
        pending = []
        for index, predicted in zip(active, predictions, strict=True):
            tokens, done = _verify_draft(drafts[index], predicted, eos, max_new_tokens)
            drafts[index] = tokens
            if not done:
                pending.append(index)
        active = pending
        if not active:
            return drafts

    # A heavily rewritten sentence may not converge quickly. Use the normal
    # decoder for just those rows. Never return a speculative suffix.
    indices = torch.tensor(active, device=device)
    outputs = model.generate(
        encoder_outputs=BaseModelOutput(last_hidden_state=encoded.index_select(0, indices)),
        attention_mask=mask.index_select(0, indices),
        use_cache=True,
        max_new_tokens=max_new_tokens,
    )
    for index, result in zip(active, outputs.tolist(), strict=True):
        drafts[index] = result
    return drafts


def _generate_correction_batch(tokenizer, model, texts: list[str], device: str, model_id: str) -> list[str]:
    import torch

    encoded = [SAGE_V11_INPUT_PREFIX + text for text in texts] if is_sage_v11_model(model_id) else texts
    batch = tokenizer(encoded, padding="longest", truncation=False, return_tensors="pt")
    width = int(batch["input_ids"].shape[1])
    max_new_tokens = min(MAX_NEW_TOKENS, max(24, width + 8))
    if len(texts) > 1 and len(texts) * max_new_tokens > MAX_BATCH_TOKENS:
        step = max(1, MAX_BATCH_TOKENS // max_new_tokens)
        return [
            result
            for i in range(0, len(texts), step)
            for result in _generate_correction_batch(tokenizer, model, texts[i:i + step], device, model_id)
        ]

    inputs = {key: value.to(device) for key, value in batch.items()}
    with torch.inference_mode():
        # These Sage checkpoints use greedy decoding. Other models may require
        # custom logits processors, beam search or a different decoder prefix.
        if model_id in {DEFAULT_MODEL_ID, "ai-forever/sage-fredt5-large", "ai-forever/sage-v1.1.0"}:
            sizes = batch["attention_mask"].sum(-1).tolist()
            # The tokenizer prepends <LM> to the encoder only.
            drafts = [row[1:size] for row, size in zip(batch["input_ids"].tolist(), sizes, strict=True)]
            outputs = _guided_decode(model, inputs, drafts, max_new_tokens)
        else:
            outputs = model.generate(**inputs, use_cache=True, max_new_tokens=max_new_tokens)
    decoded = tokenizer.batch_decode(outputs, skip_special_tokens=True)
    return [normalize_text(item) for item in decoded]


def generate_corrections(tokenizer, model, texts: list[str], device: str = "cpu", model_id: str = DEFAULT_MODEL_ID) -> list[str]:
    normalized = [normalize_text(text) for text in (texts or [])]
    if not normalized:
        return []
    if len(normalized) == 1 and not normalized[0]:
        return [""]
    try:
        return _generate_correction_batch(tokenizer, model, normalized, device, model_id)
    except RuntimeError as exc:
        if len(normalized) <= 1 or not _is_out_of_memory_error(exc):
            raise
    # Leave the handler first so the traceback no longer holds the failed batch.
    _clear_torch_device_cache(device)
    midpoint = len(normalized) // 2
    return generate_corrections(tokenizer, model, normalized[:midpoint], device, model_id) + generate_corrections(
        tokenizer, model, normalized[midpoint:], device, model_id
    )


def generate_correction(tokenizer, model, text: str, device: str = "cpu", model_id: str = DEFAULT_MODEL_ID) -> str:
    text = normalize_text(text)
    if not text:
        return ""
    generated = generate_corrections(tokenizer, model, [text], device=device, model_id=model_id)
    return generated[0] if generated else ""


def _split_for_model(tokenizer, text: str, model_id: str) -> list[tuple[int, str]]:
    """Split only over-budget input. Keep exact offsets in the unnormalized reply."""
    parts = []
    prefix = SAGE_V11_INPUT_PREFIX if is_sage_v11_model(model_id) else ""

    def split(start: int, end: int) -> None:
        fragment = text[start:end]
        if len(tokenizer.encode(prefix + normalize_text(fragment))) <= MAX_INPUT_TOKENS:
            parts.append((start, fragment))
            return
        middle = len(fragment) // 2
        # Prefer sentence endings near the middle, then ordinary word boundaries.
        boundaries = list(re.finditer(r"\s+", fragment))
        candidates = [m for m in boundaries if middle // 2 <= m.start() <= middle + middle // 2]
        sentences = [m for m in candidates if m.start() and fragment[m.start() - 1] in ".!?…"]
        if not boundaries or not middle:
            # Leave an oversized unbroken token (e.g. a URL) verbatim between windows.
            return
        gap = min(sentences or candidates or boundaries, key=lambda m: abs(m.start() - middle))
        if gap.start():
            split(start, start + gap.start())
        if gap.end() < len(fragment):
            split(start + gap.end(), end)

    split(0, len(text))
    return parts


def _unchanged(original: str, error: str = "") -> dict[str, Any]:
    return {
        "ok": not error,
        "original": original,
        "corrected": original,
        "accepted": not error,
        "changed": False,
        "suggestions": [],
        "applied": original,
        "auto_applied": False,
        **({"error": error} if error else {}),
    }


def _merge_parts(original: str, parts: list[tuple[int, dict[str, Any]]]) -> dict[str, Any]:
    if len(parts) == 1 and parts[0][1]["original"] == original:
        return parts[0][1]
    corrected = []
    suggestions = []
    cursor = 0
    protected = _protected_ranges(original)
    for start, item in parts:
        if not item["ok"]:
            return _unchanged(original, item["error"])
        corrected.extend((original[cursor:start], item["corrected"]))
        cursor = start + len(item["original"])
        for suggestion in item["suggestions"]:
            left, right = start + suggestion["start"], start + suggestion["end"]
            if not any(left < end and right > begin for begin, end in protected):
                suggestions.append({**suggestion, "start": left, "end": right})
    corrected.append(original[cursor:])
    applied = apply_suggestions(original, suggestions)
    result = "".join(corrected)
    return {
        "ok": True,
        "original": original,
        "corrected": result,
        "changed": normalize_text(result) != normalize_text(original),
        "accepted": bool(suggestions),
        "suggestions": suggestions,
        "applied": applied,
        "auto_applied": normalize_text(applied) != normalize_text(original),
    }


def correct_text(tokenizer, model, text: str, device: str = "cpu", model_id: str = DEFAULT_MODEL_ID) -> dict[str, Any]:
    return correct_texts(tokenizer, model, [text], device, model_id)[0]


def correct_texts(tokenizer, model, texts: list[str], device: str = "cpu", model_id: str = DEFAULT_MODEL_ID) -> list[dict[str, Any]]:
    originals = [text or "" for text in (texts or [])]
    windows = []
    results = {}
    for original in originals:
        if not should_check_text(original):
            results[original] = _unchanged(original)
            windows.append([(0, original)])
            continue
        try:
            windows.append(_split_for_model(tokenizer, original, model_id))
        except Exception as exc:
            results[original] = _unchanged(original, str(exc) or type(exc).__name__)
            windows.append([(0, original)])

    # Repeated cues share the same inference within a request. Always rebuild
    # suggestions from the exact original text, including its whitespace.
    check_texts = list(dict.fromkeys(part for group in windows for _, part in group if part not in results))
    if check_texts:
        try:
            outputs = generate_corrections(tokenizer, model, check_texts, device=device, model_id=model_id)
            for part, corrected in zip(check_texts, outputs, strict=True):
                results[part] = {"ok": True, **correction_payload(part, corrected)}
        except Exception as exc:
            if len(check_texts) == 1:
                results[check_texts[0]] = _unchanged(check_texts[0], str(exc) or type(exc).__name__)
        else:
            retry = [part for part in check_texts if results[part]["changed"]
                     and not results[part]["suggestions"] and len(normalize_text(part)) <= 160]
            if retry:
                try:
                    extra = generate_corrections(tokenizer, model, [part + STABILIZER_SUFFIX for part in retry], device, model_id)
                except Exception:
                    # Keep the successful first pass when the optional retry fails.
                    extra = []
                for part, corrected in zip(retry, extra):
                    stable = _stabilize_rejected_correction(part, corrected)
                    if stable:
                        results[part] = stable

        # Isolate a bad row without discarding completed corrections.
        for part in check_texts:
            if part not in results:
                results[part] = correct_text(tokenizer, model, part, device, model_id)

    return [
        _merge_parts(original, [(offset, results[part]) for offset, part in group]) if group else _unchanged(original)
        for original, group in zip(originals, windows, strict=True)
    ]
