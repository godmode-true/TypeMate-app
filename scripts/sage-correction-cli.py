#!/usr/bin/env python3
"""One-shot Sage correction CLI for TypeMate batch polish."""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

SCRIPT_DIR = Path(__file__).resolve().parent
if str(SCRIPT_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPT_DIR))

from sage_correction_lib import DEFAULT_MODEL_ID, correct_texts, load_sage_model


def resolve_device(requested: str) -> str:
    if requested and requested != "auto":
        return requested
    try:
        import torch

        return "cuda" if torch.cuda.is_available() else "cpu"
    except Exception:
        return "cpu"


def main() -> int:
    parser = argparse.ArgumentParser(description="Correct Russian texts with Sage.")
    parser.add_argument("--model", default=DEFAULT_MODEL_ID)
    parser.add_argument("--device", default="auto")
    parser.add_argument("--input", default="", help="Input file with one text per line. Defaults to stdin.")
    args = parser.parse_args()

    if args.input:
        texts = Path(args.input).read_text(encoding="utf-8").splitlines()
    else:
        sys.stdin.reconfigure(encoding="utf-8")
        texts = sys.stdin.read().splitlines()

    sys.stdout.reconfigure(encoding="utf-8")
    device = resolve_device(args.device)
    tokenizer, model = load_sage_model(args.model)
    if device != "cpu":
        model = model.to(device)
    results = correct_texts(tokenizer, model, texts, device=device)
    for item in results:
        sys.stdout.write(json.dumps(item, ensure_ascii=False) + "\n")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
