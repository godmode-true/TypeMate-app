#!/usr/bin/env python3
"""Remove hyphen dictionary keys unreachable after an earlier expansion anchor."""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path


def load_tsv(path: Path) -> dict[str, str]:
    words: dict[str, str] = {}
    for line in path.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        if "\t" not in line:
            continue
        key, value = line.split("\t", 1)
        if key and value:
            words[key] = value
    return words


def write_tsv(path: Path, words: dict[str, str]) -> None:
    lines = [f"{key}\t{value}" for key, value in words.items()]
    path.write_text("\n".join(lines) + ("\n" if lines else ""), encoding="utf-8")


def load_suffix_rules(rules_path: Path) -> list[dict]:
    return json.loads(rules_path.read_text(encoding="utf-8"))


def load_suffix_triggers(rules: list[dict]) -> set[str]:
    triggers: set[str] = set()
    for group in rules:
        shortcuts = group.get("shortcuts") or []
        if group.get("shortcut"):
            shortcuts = [*shortcuts, group["shortcut"]]
        for form in group.get("forms") or []:
            for shortcut in shortcuts:
                if form and shortcut:
                    triggers.add(f"{form}{shortcut}")
    return triggers


def is_suffix_typo_anchor(key: str, replacement: str, rules: list[dict]) -> bool:
    for group in rules:
        affix = group.get("affix") or ""
        if not affix:
            continue
        shortcuts = group.get("shortcuts") or []
        if group.get("shortcut"):
            shortcuts = [*shortcuts, group["shortcut"]]
        for form in group.get("forms") or []:
            if replacement != f"{form}-{affix}":
                continue
            for shortcut in shortcuts:
                if shortcut and key.endswith(shortcut) and len(key) > len(shortcut):
                    return True
    return False


def build_prune_anchors(
    words: dict[str, str],
    instant_words: dict[str, str],
    suffix_triggers: set[str],
    rules: list[dict],
) -> set[str]:
    anchors = set(suffix_triggers) | set(instant_words)
    for key, replacement in words.items():
        if is_suffix_typo_anchor(key, replacement, rules):
            anchors.add(key)
    return anchors


def prune_words(
    words: dict[str, str],
    instant_words: dict[str, str],
    suffix_triggers: set[str],
    rules: list[dict],
) -> tuple[dict[str, str], int]:
    anchors = build_prune_anchors(words, instant_words, suffix_triggers, rules)
    removed = 0
    changed = True
    while changed:
        changed = False
        for key in list(words):
            replacement = words[key]
            for i in range(len(key) - 1, 0, -1):
                prefix = key[:i]
                if prefix in anchors and words.get(prefix) == replacement:
                    del words[key]
                    removed += 1
                    changed = True
                    break
    return words, removed


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--words", required=True, type=Path)
    parser.add_argument("--instant", required=True, type=Path)
    parser.add_argument("--rules", required=True, type=Path)
    args = parser.parse_args()

    words = load_tsv(args.words)
    instant_words = load_tsv(args.instant)
    rules = load_suffix_rules(args.rules)
    suffix_triggers = load_suffix_triggers(rules)
    before = len(words)
    words, removed = prune_words(words, instant_words, suffix_triggers, rules)
    if removed:
        write_tsv(args.words, words)
    print(f"Pruned {removed} redundant keys ({before} -> {len(words)})", file=sys.stderr)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
