#!/usr/bin/env python3
"""Download Sage model with ASCII progress keys on stdout."""

from __future__ import annotations

import json
import sys
from pathlib import Path

SCRIPT_DIR = Path(__file__).resolve().parent
if str(SCRIPT_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPT_DIR))

from sage_correction_lib import (  # noqa: E402
    SAGE_V11_TOKENIZER_ID,
    is_sage_v11_model,
)
from transformers import AutoModelForSeq2SeqLM, AutoTokenizer, T5ForConditionalGeneration  # noqa: E402


def report(percent: int, message_key: str, message_param: str = "") -> None:
    payload = {"percent": percent, "messageKey": message_key, "messageParam": message_param}
    sys.stdout.write(json.dumps(payload, ensure_ascii=True) + "\n")
    sys.stdout.flush()


def main() -> int:
    if len(sys.argv) < 4:
        sys.stderr.write("usage: sage-download-model.py <model_id> <start_percent> <end_percent>\n")
        return 2

    model_id = sys.argv[1]
    start_percent = int(sys.argv[2])
    end_percent = int(sys.argv[3])
    mid_percent = start_percent + max(1, int((end_percent - start_percent) * 0.35))

    report(start_percent, "sage_model_tokenizer")
    if is_sage_v11_model(model_id):
        AutoTokenizer.from_pretrained(SAGE_V11_TOKENIZER_ID)
        report(mid_percent, "sage_model_weights")
        T5ForConditionalGeneration.from_pretrained(model_id)
    else:
        AutoTokenizer.from_pretrained(model_id)
        report(mid_percent, "sage_model_weights")
        AutoModelForSeq2SeqLM.from_pretrained(model_id)
    report(end_percent, "sage_model_done")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
