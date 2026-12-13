#!/usr/bin/env python3
"""Benchmark the running TypeMate Sage TCP service on a real text sample."""

from __future__ import annotations

import argparse
import json
import socket
import statistics
import time
from pathlib import Path


def read_endpoint(path: Path) -> dict:
    return json.loads(path.read_text(encoding="utf-8"))


def request(endpoint: dict, payload: dict, timeout: float) -> dict:
    host = endpoint.get("host") or "127.0.0.1"
    port = int(endpoint.get("port") or 0)
    token = endpoint.get("token") or ""
    payload = {**payload, "token": token}
    with socket.create_connection((host, port), timeout=timeout) as sock:
        sock.settimeout(timeout)
        sock.sendall((json.dumps(payload, ensure_ascii=False) + "\n").encode("utf-8"))
        chunks: list[bytes] = []
        while True:
            chunk = sock.recv(65536)
            if not chunk:
                break
            chunks.append(chunk)
            if b"\n" in chunk:
                break
    return json.loads(b"".join(chunks).split(b"\n", 1)[0].decode("utf-8"))


def sample_sentences(text: str, limit: int) -> list[str]:
    parts: list[str] = []
    for raw_line in text.replace("\r\n", "\n").replace("\r", "\n").split("\n"):
        line = raw_line.strip()
        if not line:
            continue
        if ":" in line:
            line = line.split(":", 1)[1].strip()
        if len(line) >= 12:
            parts.append(line)
        if len(parts) >= limit:
            break
    return parts


def benchmark(endpoint: dict, texts: list[str], batch_size: int, timeout: float) -> dict:
    status = request(endpoint, {"action": "ping"}, timeout)
    if not status.get("ready"):
        raise RuntimeError(status.get("error", "Sage service is not ready"))
    durations: list[float] = []
    ok = 0
    started = time.perf_counter()
    for index in range(0, len(texts), batch_size):
        chunk = texts[index : index + batch_size]
        action = "correct_batch" if len(chunk) > 1 else "correct"
        payload = {"id": f"bench-{index}", "action": action}
        if action == "correct_batch":
            payload["texts"] = chunk
        else:
            payload["text"] = chunk[0]
        before = time.perf_counter()
        response = request(endpoint, payload, timeout)
        durations.append(time.perf_counter() - before)
        if response.get("ok"):
            results = response.get("results", []) if action == "correct_batch" else [response]
            if len(results) == len(chunk):
                ok += sum(row.get("ok") is True for row in results)
    elapsed = time.perf_counter() - started
    return {
        "model": status.get("model"),
        "device": status.get("device"),
        "batchSize": batch_size,
        "sentences": len(texts),
        "ok": ok,
        "elapsedSeconds": round(elapsed, 3),
        "sentencesPerSecond": round(ok / elapsed, 3) if elapsed > 0 else 0,
        "medianRequestSeconds": round(statistics.median(durations), 3) if durations else 0,
    }


def main() -> int:
    parser = argparse.ArgumentParser(description="Benchmark TypeMate Sage runtime throughput.")
    parser.add_argument("--endpoint-file", required=True, type=Path)
    parser.add_argument("--input", required=True, type=Path)
    parser.add_argument("--limit", type=int, default=40)
    parser.add_argument("--batch-size", type=int, default=6)
    parser.add_argument("--timeout", type=float, default=180.0)
    args = parser.parse_args()

    endpoint = read_endpoint(args.endpoint_file)
    texts = sample_sentences(args.input.read_text(encoding="utf-8"), max(1, args.limit))
    if not texts:
        raise SystemExit("No benchmarkable text found.")

    result = benchmark(endpoint, texts, max(1, args.batch_size), args.timeout)
    print(json.dumps(result, ensure_ascii=False))
    return 0 if result["ok"] == len(texts) else 1


if __name__ == "__main__":
    raise SystemExit(main())
