#!/usr/bin/env python3
"""
English tutor prototype — zero-dependency server.

Serves the static web app and proxies the three Ollama endpoints we need:
  POST /api/chat        -> Ollama /v1/chat/completions   (SSE pass-through)
  POST /api/transcribe  -> Ollama /v1/audio/transcriptions (multipart pass-through)
  POST /api/speak       -> Ollama /v1/audio/speech       (WAV bytes)
  POST /api/corpus      -> save practice clip for the STT eval corpus
  GET  /api/config      -> model names for the frontend
  GET  /api/voices      -> phonon voices via /api/show
  GET  /api/health      -> ollama version + loaded models

Run:  python3 server.py    (then open http://localhost:8765)
Env:  OLLAMA_HOST_URL (default http://localhost:11434), PORT (default 8765),
      CHAT_MODEL, STT_MODEL, TTS_MODEL
"""

import json
import os
import time
import urllib.error
import urllib.parse
import urllib.request
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer

OLLAMA = os.environ.get("OLLAMA_HOST_URL", "http://localhost:11434").rstrip("/")
PORT = int(os.environ.get("PORT", "8765"))
CHAT_MODEL = os.environ.get("CHAT_MODEL", "gemma4:e4b")
STT_MODEL = os.environ.get("STT_MODEL", "gemma4:e4b")
TTS_MODEL = os.environ.get("TTS_MODEL", "phonon")
STATIC_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "static")
CORPUS_DIR = os.environ.get(
    "SPEAKEASY_CORPUS_DIR",
    os.path.join(os.path.dirname(os.path.abspath(__file__)), "evals", "corpus"))


class Handler(SimpleHTTPRequestHandler):
    def __init__(self, *args, **kwargs):
        super().__init__(*args, directory=STATIC_DIR, **kwargs)

    # ---------- helpers ----------

    def _read_body(self) -> bytes:
        length = int(self.headers.get("Content-Length", 0))
        return self.rfile.read(length)

    def _json(self, code: int, obj) -> None:
        payload = json.dumps(obj).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)

    def _proxy_error(self, exc: urllib.error.URLError) -> None:
        if isinstance(exc, urllib.error.HTTPError):
            body = exc.read()
            try:
                detail = json.loads(body).get("error", body.decode(errors="replace"))
            except Exception:
                detail = body.decode(errors="replace")
            self._json(exc.code, {"error": str(detail)})
        else:
            self._json(502, {"error": f"cannot reach Ollama at {OLLAMA}: {exc.reason}"})

    # ---------- routes ----------

    def do_GET(self):
        if self.path == "/api/health":
            return self.health()
        if self.path == "/api/config":
            return self._json(200, {
                "chat_model": CHAT_MODEL,
                "stt_model": STT_MODEL,
                "tts_model": TTS_MODEL,
            })
        if self.path == "/api/voices":
            return self.voices()
        return super().do_GET()

    def do_POST(self):
        if self.path == "/api/chat":
            return self.chat()
        if self.path == "/api/transcribe":
            return self.transcribe()
        if self.path == "/api/speak":
            return self.speak()
        if self.path.startswith("/api/corpus"):
            return self.corpus()
        self.send_error(404)

    def health(self):
        try:
            with urllib.request.urlopen(OLLAMA + "/api/version", timeout=3) as r:
                version = json.loads(r.read()).get("version", "?")
            with urllib.request.urlopen(OLLAMA + "/api/tags", timeout=3) as r:
                models = [m["name"] for m in json.loads(r.read()).get("models", [])]
            self._json(200, {"ok": True, "version": version, "models": models})
        except Exception as exc:  # noqa: BLE001
            self._json(502, {"ok": False, "error": str(exc)})

    def voices(self):
        data = json.dumps({"model": TTS_MODEL}).encode()
        req = urllib.request.Request(
            OLLAMA + "/api/show", data=data,
            headers={"Content-Type": "application/json"},
        )
        try:
            with urllib.request.urlopen(req, timeout=10) as r:
                info = json.loads(r.read())
            names = []
            for v in info.get("voices") or []:
                if isinstance(v, str):
                    names.append(v)
                elif isinstance(v, dict):
                    name = v.get("name") or v.get("voice") or ""
                    if name:
                        names.append(name)
            self._json(200, {"model": TTS_MODEL, "voices": names})
        except urllib.error.HTTPError as exc:
            self._proxy_error(exc)
        except Exception as exc:  # noqa: BLE001
            self._json(200, {"model": TTS_MODEL, "voices": []})

    def chat(self):
        """Forward the chat request (with model injected) and stream SSE back."""
        body = json.loads(self._read_body())
        body.setdefault("model", CHAT_MODEL)
        body["stream"] = True
        body.setdefault("think", False)   # skip thinking tokens: faster tutor turns
        req = urllib.request.Request(
            OLLAMA + "/v1/chat/completions",
            data=json.dumps(body).encode(),
            headers={"Content-Type": "application/json"},
        )
        try:
            with urllib.request.urlopen(req) as upstream:
                self.send_response(200)
                self.send_header("Content-Type", "text/event-stream")
                self.send_header("Cache-Control", "no-cache")
                self.end_headers()
                while True:
                    chunk = upstream.read1(4096)
                    if not chunk:
                        break
                    self.wfile.write(chunk)
                    self.wfile.flush()
        except urllib.error.HTTPError as exc:
            self._proxy_error(exc)
        except (urllib.error.URLError, ConnectionError) as exc:
            self._proxy_error(exc)

    def transcribe(self):
        """Pass the multipart form (file + model) straight to Ollama."""
        body = self._read_body()
        req = urllib.request.Request(
            OLLAMA + "/v1/audio/transcriptions",
            data=body,
            headers={"Content-Type": self.headers.get("Content-Type", "")},
        )
        try:
            with urllib.request.urlopen(req, timeout=120) as r:
                payload = r.read()
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(payload)))
            self.end_headers()
            self.wfile.write(payload)
        except urllib.error.HTTPError as exc:
            self._proxy_error(exc)
        except (urllib.error.URLError, ConnectionError) as exc:
            self._proxy_error(exc)

    def speak(self):
        """Text -> speech. Streams WAV bytes back to the browser."""
        body = json.loads(self._read_body())
        body.setdefault("model", TTS_MODEL)
        if "text" in body and "input" not in body:
            body["input"] = body.pop("text")   # OpenAI API uses "input"
        req = urllib.request.Request(
            OLLAMA + "/v1/audio/speech",
            data=json.dumps(body).encode(),
            headers={"Content-Type": "application/json"},
        )
        try:
            with urllib.request.urlopen(req, timeout=120) as upstream:
                self.send_response(200)
                self.send_header("Content-Type", "audio/wav")
                self.end_headers()
                while True:
                    chunk = upstream.read1(65536)
                    if not chunk:
                        break
                    self.wfile.write(chunk)
                    self.wfile.flush()
        except urllib.error.HTTPError as exc:
            self._proxy_error(exc)
        except (urllib.error.URLError, ConnectionError) as exc:
            self._proxy_error(exc)

    def corpus(self):
        """Save a practice clip (WAV body + transcript in ?text=) for the
        offline STT eval corpus. Fire-and-forget; never blocks the chat."""
        try:
            wav = self._read_body()
            query = urllib.parse.urlparse(self.path).query
            text = urllib.parse.parse_qs(query).get("text", [""])[0]
            os.makedirs(CORPUS_DIR, exist_ok=True)
            stamp = time.strftime("%Y%m%d-%H%M%S")
            base = os.path.join(CORPUS_DIR, stamp)
            n = 0
            while os.path.exists(base + ".wav"):
                n += 1
                base = os.path.join(CORPUS_DIR, f"{stamp}-{n}")
            with open(base + ".wav", "wb") as f:
                f.write(wav)
            with open(base + ".txt", "w", encoding="utf-8") as f:
                f.write(text)
            self._json(200, {"ok": True, "file": os.path.basename(base)})
        except Exception as exc:  # noqa: BLE001 — logging must never break practice
            self._json(500, {"ok": False, "error": str(exc)})

    def log_message(self, fmt, *args):  # quieter logs
        if self.path.startswith("/api/speak") or self.path.startswith("/api/transcribe"):
            return
        super().log_message(fmt, *args)


if __name__ == "__main__":
    server = ThreadingHTTPServer(("127.0.0.1", PORT), Handler)
    print(f"SpeakEasy -> http://localhost:{PORT}  (Ollama: {OLLAMA})")
    server.serve_forever()
