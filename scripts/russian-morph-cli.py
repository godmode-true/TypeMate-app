#!/usr/bin/env python3
"""CLI entry for TypeMate Russian morphology word-form proposals."""

from __future__ import annotations

import sys


def _configure_stdio() -> None:
    # HiddenProcess redirects stdout to a file under the Windows ANSI code page.
    # Force UTF-8 so Cyrillic JSON never depends on the active console encoding.
    for stream in (sys.stdout, sys.stderr):
        try:
            stream.reconfigure(encoding="utf-8")
        except Exception:
            pass


from russian_morph_lib import main

if __name__ == "__main__":
    _configure_stdio()
    raise SystemExit(main())
