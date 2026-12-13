#!/usr/bin/env python3
"""TCP/stdio client for the TypeMate Sage correction service."""

from __future__ import annotations

import argparse
import json
import socket
import sys
from pathlib import Path
from typing import Any


def read_endpoint(path: Path) -> dict[str, Any]:
    if not path.exists():
        return {}
    try:
        payload = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        return {}
    return payload if isinstance(payload, dict) else {}


def request_once(endpoint: dict[str, Any], payload: dict[str, Any], timeout: float = 120.0) -> dict[str, Any]:
    host = str(endpoint.get("host") or "127.0.0.1")
    port = int(endpoint.get("port") or 0)
    token = str(endpoint.get("token") or "")
    if port <= 0:
        raise RuntimeError("Sage endpoint is missing a valid port.")

    body = dict(payload)
    if token:
        body["token"] = token
    message = json.dumps(body, ensure_ascii=False) + "\n"

    with socket.create_connection((host, port), timeout=timeout) as sock:
        sock.settimeout(timeout)
        sock.sendall(message.encode("utf-8"))
        chunks: list[bytes] = []
        while True:
            part = sock.recv(65536)
            if not part:
                break
            chunks.append(part)
            if b"\n" in part:
                break
    raw = b"".join(chunks).decode("utf-8", errors="replace").strip()
    if not raw:
        raise RuntimeError("Sage service returned an empty response.")
    return json.loads(raw.partition("\n")[0])


def main() -> int:
    parser = argparse.ArgumentParser(description="TypeMate Sage correction client")
    parser.add_argument("--endpoint-file", required=True)
    parser.add_argument("--ping", action="store_true")
    parser.add_argument("--action", default="correct_batch")
    parser.add_argument("--input", default="", help="Input file with one text per line.")
    parser.add_argument("--output", default="", help="Optional output file for JSONL results.")
    parser.add_argument("--timeout", type=float, default=120.0)
    args = parser.parse_args()

    endpoint = read_endpoint(Path(args.endpoint_file))
    if not endpoint:
        print("Sage endpoint file is missing or invalid.", file=sys.stderr)
        return 2

    if args.ping:
        response = request_once(endpoint, {"id": "ping", "action": "ping"}, timeout=min(args.timeout, 10.0))
        sys.stdout.write(json.dumps(response, ensure_ascii=False) + "\n")
        return 0 if response.get("ok") and response.get("ready") else 1

    source = Path(args.input).read_text(encoding="utf-8") if args.input else sys.stdin.read()
    # A Unicode line separator inside a cue must not shift the remaining results.
    texts = source.removesuffix("\n").split("\n") if source else []

    response = request_once(
        endpoint,
        {"id": "batch-1", "action": args.action, "texts": texts},
        timeout=args.timeout,
    )
    if not response.get("ok"):
        print(response.get("error") or "Sage request failed.", file=sys.stderr)
        return 1

    results = response.get("results")
    if not isinstance(results, list) or len(results) != len(texts) or any(
        not isinstance(item, dict) or not item.get("ok") or item.get("original") != text
        for item, text in zip(results, texts)
    ):
        print("Sage returned failed, missing or mismatched batch results.", file=sys.stderr)
        return 1

    lines = [json.dumps(item, ensure_ascii=False) for item in results]
    output = "\n".join(lines)
    if args.output:
        Path(args.output).write_text(output + ("\n" if output else ""), encoding="utf-8")
    else:
        sys.stdout.write(output + ("\n" if output else ""))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
