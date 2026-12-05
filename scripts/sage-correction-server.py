#!/usr/bin/env python3
"""Long-running Sage correction service for TypeMate (stdio or TCP)."""

from __future__ import annotations

import argparse
import json
import multiprocessing
import os
import socketserver
import sys
import threading
import time
import traceback
import uuid
from pathlib import Path
from typing import Any

SCRIPT_DIR = Path(__file__).resolve().parent
if str(SCRIPT_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPT_DIR))

from sage_correction_lib import (  # noqa: E402
    DEFAULT_MODEL_ID,
    DISTILLED_FALLBACK_MODEL_ID,
    FALLBACK_MODEL_ID,
    correct_text,
    correct_texts,
    load_sage_model,
    prepare_sage_model_for_device,
    words_known,
)


def emit(payload: dict) -> None:
    sys.stdout.write(json.dumps(payload, ensure_ascii=False) + "\n")
    sys.stdout.flush()


def log(message: str) -> None:
    sys.stderr.write(message + "\n")
    sys.stderr.flush()


def resolve_device(requested: str) -> str:
    if requested and requested != "auto":
        return requested
    try:
        import torch

        return "cuda" if torch.cuda.is_available() else "cpu"
    except Exception:
        return "cpu"


def resolve_thread_count(requested: str) -> int:
    value = str(requested or "auto").strip().lower()
    cpu_count = multiprocessing.cpu_count() or 1
    if value in {"", "auto"}:
        reserve = 2 if cpu_count >= 8 else 1
        return max(1, cpu_count - reserve)
    if value in {"all", "max"}:
        return max(1, cpu_count)
    try:
        return max(1, min(cpu_count, int(value)))
    except ValueError:
        reserve = 2 if cpu_count >= 8 else 1
        return max(1, cpu_count - reserve)


def configure_runtime_resources(requested_threads: str) -> int:
    threads = resolve_thread_count(requested_threads)
    os.environ["TYPEMATE_SAGE_THREADS"] = str(threads)
    os.environ.setdefault("OMP_NUM_THREADS", str(threads))
    os.environ.setdefault("MKL_NUM_THREADS", str(threads))
    try:
        import torch

        torch.set_num_threads(threads)
        try:
            torch.set_num_interop_threads(max(1, min(2, threads // 2 or 1)))
        except RuntimeError:
            pass
    except Exception:
        pass
    return threads


def load_model(model_id: str, device: str):
    candidates = [model_id]
    if model_id == DEFAULT_MODEL_ID:
        candidates.append(FALLBACK_MODEL_ID)
        candidates.append(DISTILLED_FALLBACK_MODEL_ID)

    last_error = None
    for candidate in candidates:
        try:
            tokenizer, model = load_sage_model(candidate)
            model = prepare_sage_model_for_device(model, device, candidate)
            return tokenizer, model, candidate
        except Exception as error:  # noqa: BLE001
            last_error = error
            log(f"Failed to load {candidate}: {error}")
    if last_error:
        raise last_error
    tokenizer, model = load_sage_model(model_id)
    model = prepare_sage_model_for_device(model, device, model_id)
    return tokenizer, model, model_id


class ModelRegistry:
    def __init__(self, device: str) -> None:
        self._device = device
        self._accurate: tuple[Any, Any, str] | None = None

    def set_accurate(self, bundle: tuple[Any, Any, str]) -> None:
        self._accurate = bundle

    def for_tier(self, tier: Any) -> tuple[Any, Any, str] | None:
        return self._accurate

    def status(self) -> dict:
        return {"accurate": self._accurate[2] if self._accurate else None}


def handle_request(registry: ModelRegistry, device: str, request: dict) -> dict:
    request_id = request.get("id", "")
    action = str(request.get("action") or "correct").strip().lower()
    if action == "ping":
        status = registry.status()
        return {
            "id": request_id,
            "ok": True,
            "ready": True,
            "device": device,
            "model": status["accurate"],
        }

    if action == "dict_check":
        words = request.get("words") or []
        if not isinstance(words, list):
            words = []
        return {"id": request_id, "ok": True, "known": words_known([str(item) for item in words])}

    bundle = registry.for_tier(request.get("tier"))
    if not bundle:
        return {"id": request_id, "ok": False, "error": "model not ready"}
    tokenizer, model, model_id = bundle

    if action == "correct_batch":
        texts = request.get("texts") or []
        if not isinstance(texts, list):
            texts = []
        results = correct_texts(tokenizer, model, [str(item) for item in texts], device=device, model_id=model_id)
        return {"id": request_id, "ok": True, "results": results, "model": model_id}

    text = str(request.get("text") or "")
    result = correct_text(tokenizer, model, text, device=device, model_id=model_id)
    result["id"] = request_id
    result["model"] = model_id
    return result


def write_endpoint_file(path: Path, host: str, port: int, model_id: str, token: str) -> None:
    payload = {"host": host, "port": port, "pid": os.getpid(), "model": model_id, "token": token}
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(payload, ensure_ascii=False), encoding="utf-8")


def starting_file_for_endpoint(endpoint_file: Path) -> Path:
    return endpoint_file.with_name("server.starting.json")


def process_alive(pid: int) -> bool:
    if pid <= 0:
        return False
    if os.name == "nt":
        # os.kill(pid, 0) terminates on Windows — never use it for liveness.
        import ctypes

        process_query_limited_information = 0x1000
        handle = ctypes.windll.kernel32.OpenProcess(process_query_limited_information, False, int(pid))
        if handle:
            ctypes.windll.kernel32.CloseHandle(handle)
            return True
        return False
    try:
        os.kill(pid, 0)
        return True
    except OSError:
        return False
    except Exception:  # noqa: BLE001
        return False


def read_json_file(path: Path) -> dict[str, Any]:
    try:
        payload = json.loads(path.read_text(encoding="utf-8"))
    except Exception:  # noqa: BLE001
        return {}
    return payload if isinstance(payload, dict) else {}


def write_starting_file(path: Path, model_id: str) -> bool:
    """Atomically claim the startup lock. Returns False if another live starter owns it."""
    payload = {
        "pid": os.getpid(),
        "model": model_id,
        "startedAt": time.strftime("%Y-%m-%dT%H:%M:%S"),
    }
    path.parent.mkdir(parents=True, exist_ok=True)
    raw = json.dumps(payload, ensure_ascii=False).encode("utf-8")
    for _ in range(5):
        try:
            fd = os.open(str(path), os.O_CREAT | os.O_EXCL | os.O_WRONLY)
            try:
                os.write(fd, raw)
            finally:
                os.close(fd)
            return True
        except FileExistsError:
            # Peer may still be writing the JSON — wait before treating as stale.
            time.sleep(0.15)
            existing = read_json_file(path)
            existing_pid = int(existing.get("pid") or 0)
            if not existing_pid:
                time.sleep(0.35)
                existing = read_json_file(path)
                existing_pid = int(existing.get("pid") or 0)
            if existing_pid == os.getpid():
                return True
            if existing_pid and process_alive(existing_pid):
                return False
            clear_starting_file(path)
        except OSError:
            return False
    return False


def clear_starting_file(path: Path) -> None:
    try:
        path.unlink(missing_ok=True)
    except OSError:
        pass


def another_sage_instance_owns_endpoint(endpoint_file: Path) -> bool:
    """True when a live peer already serves or is loading this endpoint path."""
    my_pid = os.getpid()
    endpoint = read_json_file(endpoint_file)
    endpoint_pid = int(endpoint.get("pid") or 0)
    if endpoint_pid and endpoint_pid != my_pid and process_alive(endpoint_pid):
        return True
    starting = read_json_file(starting_file_for_endpoint(endpoint_file))
    starting_pid = int(starting.get("pid") or 0)
    if starting_pid and starting_pid != my_pid and process_alive(starting_pid):
        return True
    return False


def process_line(
    registry: ModelRegistry,
    device: str,
    line: str,
    expected_token: str = "",
    inference_lock: threading.Lock | None = None,
) -> dict | None:
    raw = line.strip()
    if not raw:
        return None
    if raw == "__shutdown__":
        return {"event": "stopped", "ok": True}
    try:
        request = json.loads(raw)
    except json.JSONDecodeError as exc:
        return {"ok": False, "error": f"invalid json: {exc}"}
    token = str(request.get("token") or "")
    if expected_token and token != expected_token:
        return {"id": request.get("id", ""), "ok": False, "error": "invalid token"}

    action = str(request.get("action") or "correct").strip().lower()
    # Keep ping unlocked so readiness checks never race CUDA inference.
    if action == "ping":
        try:
            return handle_request(registry, device, request)
        except Exception as exc:
            return {"id": request.get("id", ""), "ok": False, "error": str(exc)}

    try:
        if inference_lock is None:
            return handle_request(registry, device, request)
        with inference_lock:
            return handle_request(registry, device, request)
    except Exception as exc:
        return {"id": request.get("id", ""), "ok": False, "error": str(exc)}


def run_stdio_service(registry: ModelRegistry, device: str, model_id: str) -> int:
    emit({"ok": True, "ready": True, "model": model_id, "device": device, "event": "started"})
    for raw_line in sys.stdin:
        response = process_line(registry, device, raw_line)
        if not response:
            continue
        emit(response)
        if response.get("event") == "stopped":
            return 0
    return 0


def run_tcp_service(registry: ModelRegistry, device: str, model_id: str, endpoint_file: Path) -> int:
    service_token = uuid.uuid4().hex
    state: dict[str, Any] = {"shutdown": False, "lock": threading.Lock()}

    class SageTcpHandler(socketserver.StreamRequestHandler):
        def handle(self) -> None:
            while not state["shutdown"]:
                raw = self.rfile.readline()
                if not raw:
                    break
                response = process_line(
                    registry,
                    device,
                    raw.decode("utf-8"),
                    service_token,
                    inference_lock=state["lock"],
                )
                if not response:
                    continue
                payload = (json.dumps(response, ensure_ascii=False) + "\n").encode("utf-8")
                self.wfile.write(payload)
                self.wfile.flush()
                if response.get("event") == "stopped":
                    state["shutdown"] = True
                    server = state.get("server")
                    if server is not None:
                        threading.Thread(target=server.shutdown, daemon=True).start()
                    break

    class ThreadingTcpServer(socketserver.ThreadingMixIn, socketserver.TCPServer):
        allow_reuse_address = True
        daemon_threads = True

    starting_file = starting_file_for_endpoint(endpoint_file)
    try:
        with ThreadingTcpServer(("127.0.0.1", 0), SageTcpHandler) as server:
            state["server"] = server
            host, port = server.server_address
            write_endpoint_file(endpoint_file, host, int(port), model_id, service_token)
            clear_starting_file(starting_file)
            emit({"ok": True, "ready": True, "model": model_id, "device": device, "event": "started", "port": port})
            log(f"Sage TCP service listening on {host}:{port}")
            server.serve_forever()
    finally:
        clear_starting_file(starting_file)
        try:
            endpoint_file.unlink(missing_ok=True)
        except OSError:
            pass
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description="TypeMate Sage correction service")
    parser.add_argument("--model", default=os.environ.get("TYPEMATE_SAGE_MODEL", DEFAULT_MODEL_ID))
    parser.add_argument("--device", default=os.environ.get("TYPEMATE_SAGE_DEVICE", "auto"))
    parser.add_argument("--threads", default=os.environ.get("TYPEMATE_SAGE_THREADS", "auto"))
    parser.add_argument("--serve", action="store_true", help="Keep model loaded and serve TCP requests.")
    parser.add_argument("--endpoint-file", default="", help="Write TCP endpoint JSON after the model is ready.")
    # Kept for older TypeMate builds that still pass the flag; ignored by design.
    parser.add_argument("--fast-model", default="", help=argparse.SUPPRESS)
    args = parser.parse_args()

    endpoint_file = Path(args.endpoint_file) if args.endpoint_file else Path()
    starting_file = starting_file_for_endpoint(endpoint_file) if endpoint_file != Path() else Path()

    if args.serve:
        if endpoint_file == Path():
            emit({"ok": False, "ready": False, "error": "--serve requires --endpoint-file"})
            return 1
        if another_sage_instance_owns_endpoint(endpoint_file):
            log("Sage startup skipped: another instance already owns this endpoint")
            emit({"ok": True, "ready": True, "event": "already-running"})
            return 0
        if not write_starting_file(starting_file, args.model):
            log("Sage startup skipped: failed to claim startup lock")
            emit({"ok": True, "ready": True, "event": "already-running"})
            return 0
        log(f"Sage startup lock written pid={os.getpid()}")

    threads = configure_runtime_resources(args.threads)
    device = resolve_device(args.device)
    log(f"Sage resource governor: device={device}, threads={threads}")
    registry = ModelRegistry(device)

    try:
        tokenizer, model, loaded_model_id = load_model(args.model, device)
        registry.set_accurate((tokenizer, model, loaded_model_id))
        # First CUDA/CPU generate is often 30–120s; warm before accepting editor requests
        # so the status bar does not sit on Sage 0/N looking frozen.
        try:
            correct_text(
                tokenizer,
                model,
                "Прогрев модели Sage перед проверкой текста.",
                device=device,
                model_id=loaded_model_id,
            )
            log("Sage model warmup complete")
        except Exception as warmup_error:  # noqa: BLE001
            log(f"Sage warmup skipped: {warmup_error}")
    except Exception as exc:
        if starting_file != Path():
            clear_starting_file(starting_file)
        emit({"ok": False, "ready": False, "error": str(exc)})
        log(traceback.format_exc())
        return 1

    if args.serve:
        return run_tcp_service(registry, device, loaded_model_id, endpoint_file)

    return run_stdio_service(registry, device, loaded_model_id)


if __name__ == "__main__":
    raise SystemExit(main())
