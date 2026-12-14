#!/usr/bin/env python3
"""STT eval: synthesize English scripts with phonon (TTS), transcribe them
with the configured STT model, and report word error rate (WER).

No microphone needed — phonon provides the "speaker". This measures the
STT model against clean synthesized speech (a baseline, not your accent).

Usage:  python3 evals/run_stt.py [--model gemma4:e4b] [--voice default]
Requires the SpeakEasy server (or plain Ollama) to be up.
"""
import argparse
import json
import re
import sys
import time
import urllib.request
import uuid
from pathlib import Path

SERVER = "http://127.0.0.1:8765"


def load_scripts() -> list[str]:
    path = Path(__file__).parent / "scripts.md"
    out = []
    for line in path.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        out.append(line)
    return out


def normalize(text: str) -> list[str]:
    text = text.lower()
    text = re.sub(r"[^a-z0-9' ]", " ", text)
    return text.split()


def levenshtein(a: list[str], b: list[str]) -> int:
    prev = list(range(len(b) + 1))
    for i, wa in enumerate(a, 1):
        cur = [i] + [0] * len(b)
        for j, wb in enumerate(b, 1):
            cur[j] = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (wa != wb))
        prev = cur
    return prev[-1]


def wer(ref: str, hyp: str) -> tuple[float, int]:
    r, h = normalize(ref), normalize(hyp)
    if not r:
        return 0.0, 0
    return levenshtein(r, h) / len(r), levenshtein(r, h)


def synthesize(text: str, voice: str) -> bytes:
    req = urllib.request.Request(
        f"{SERVER}/api/speak",
        data=json.dumps({"text": text, "voice": voice}).encode(),
        headers={"Content-Type": "application/json"},
    )
    with urllib.request.urlopen(req, timeout=120) as r:
        return r.read()


def transcribe(wav: bytes, model: str) -> str:
    boundary = "----speakeasy-eval" + uuid.uuid4().hex
    body = b""
    body += f"--{boundary}\r\nContent-Disposition: form-data; name=\"model\"\r\n\r\n{model}\r\n".encode()
    body += (f"--{boundary}\r\nContent-Disposition: form-data; name=\"file\"; "
             f"filename=\"audio.wav\"\r\nContent-Type: audio/wav\r\n\r\n").encode()
    body += wav + f"\r\n--{boundary}--\r\n".encode()
    req = urllib.request.Request(
        f"{SERVER}/api/transcribe", data=body,
        headers={"Content-Type": f"multipart/form-data; boundary={boundary}"},
    )
    with urllib.request.urlopen(req, timeout=300) as r:
        return json.loads(r.read()).get("text", "")


def run_corpus(args) -> int:
    """Evaluate over recorded practice clips (evals/corpus/*.wav).
    Ground truth: a sibling .gold.txt file you write after reviewing the
    .txt (what the STT heard). Pairs without .gold.txt are skipped."""
    corpus = Path(args.corpus)
    pairs = sorted(p for p in corpus.glob("*.wav")
                   if p.with_suffix(".gold.txt").exists())
    skipped = len(list(corpus.glob("*.wav"))) - len(pairs)
    if not pairs:
        print(f"No reviewable clips yet ({skipped} clips awaiting a .gold.txt).")
        return 0
    print(f"STT corpus eval: {len(pairs)} clips ({skipped} awaiting review) → {args.model}\n")
    rows, total_err, total_words, t0 = [], 0, 0, time.time()
    for wav_path in pairs:
        gold = wav_path.with_suffix(".gold.txt").read_text(encoding="utf-8").strip()
        hyp = transcribe(wav_path.read_bytes(), args.model).strip()
        rate, err = wer(gold, hyp)
        total_err += err
        total_words += len(normalize(gold))
        rows.append(err == 0)
        mark = "✓" if err == 0 else "✗"
        print(f"{mark} {wav_path.name}  WER {rate * 100:5.1f}%  «{hyp}»")
        sys.stdout.flush()
    overall = total_err / max(1, total_words)
    print(f"\n— {args.model} on YOUR recordings —")
    print(f"Word error rate : {overall * 100:.1f}%  ({total_err} errors / {total_words} words)")
    print(f"Perfect clips   : {sum(rows)}/{len(rows)}")
    print(f"Wall time       : {time.time() - t0:.0f}s")
    return 0


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--model", default="gemma4:e4b")
    ap.add_argument("--voice", default="default")
    ap.add_argument("--corpus", metavar="DIR",
                    help="evaluate recorded clips instead of synthesizing scripts")
    args = ap.parse_args()

    if args.corpus:
        return run_corpus(args)

    scripts = load_scripts()
    print(f"STT eval: {len(scripts)} scripts → phonon ({args.voice}) → {args.model}\n")
    rows, total_err, total_words, t0 = [], 0, 0, time.time()
    for i, script in enumerate(scripts, 1):
        wav = synthesize(script, args.voice)
        hyp = transcribe(wav, args.model).strip()
        rate, err = wer(script, hyp)
        total_err += err
        total_words += len(normalize(script))
        mark = "✓" if err == 0 else "✗"
        rows.append((i, script, hyp, rate, mark))
        print(f"{mark} [{i:02d}] WER {rate * 100:5.1f}%  «{hyp}»")
        sys.stdout.flush()

    overall = total_err / max(1, total_words)
    perfect = sum(1 for r in rows if r[4] == "✓")
    print(f"\n— {args.model} on phonon speech —")
    print(f"Word error rate : {overall * 100:.1f}%  ({total_err} errors / {total_words} words)")
    print(f"Perfect scripts : {perfect}/{len(rows)}")
    print(f"Wall time       : {time.time() - t0:.0f}s")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())