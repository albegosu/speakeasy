# English Tutor — local voice conversation with Ollama

Speak English with an AI tutor, 100% locally: microphone →
speech-to-text → chat tutor (streaming) → text-to-speech, sentence by
sentence. No accounts, no cloud, no pip dependencies.

## Stack

| Piece | Model | Ollama endpoint |
|---|---|---|
| Tutor (chat) | `gemma4:e4b` | `/v1/chat/completions` (SSE) |
| Transcription (STT) | `gemma4:e4b` | `/v1/audio/transcriptions` |
| Voice (TTS) | `phonon` (37 voices) | `/v1/audio/speech` |

A single chat/STT model in memory plus phonon (~150 MB). Requires
Ollama ≥ 0.40.12 (tested with 0.40.22 on macOS / Apple Silicon).

## Run

```bash
python3 server.py          # http://localhost:8765
```

Optional environment variables: `PORT`, `OLLAMA_HOST_URL`, `CHAT_MODEL`,
`STT_MODEL`, `TTS_MODEL`.

## Usage

1. Open http://localhost:8765 and grant microphone permission.
2. Pick a level (A1–C1), a topic and a voice; the tutor greets you.
3. Press 🎙️ and speak; recording stops automatically after a pause
   (auto-stop) or when you press it again. You can also type.
4. The reply streams in as it is generated and is spoken sentence by
   sentence (first sentence in ~1–2 s). Pressing 🎙️ while it talks cuts
   the audio.

## Persistence (localStorage)

- History (last 100 messages) and preferences (level, topic, voice,
  auto-stop, speak replies) are stored in the browser's `localStorage`
  (`englishTutor.history.v1` / `englishTutor.prefs.v1`).
- Reloading restores the conversation without repeating the greeting.
- «✧ new chat» clears the history and starts over (asks for confirmation).
- The model only sees the last 20 messages as context.

## Architecture

- `server.py` — stdlib-only server: static files + proxy to Ollama
  (`/api/chat` passes the SSE stream through; `/api/transcribe` and
  `/api/speak` forward multipart/JSON). No pip dependencies.
- `static/app.js` — recording with `AudioContext` + `ScriptProcessor`,
  resampling to 16 kHz mono 16-bit WAV in the browser, energy-based VAD
  (auto-stop after 1.4 s of silence), SSE parsing and a sequential
  sentence-by-sentence TTS queue.
- The server listens on `127.0.0.1` only.

## Known limitations / next steps

- No real barge-in (interruption by voice): the microphone is disabled
  while the tutor speaks; it can be cut with a click.
- Simple energy-based VAD; ambient noise may trigger or delay the
  auto-stop.
- `ScriptProcessorNode` is deprecated (works in all browsers;
  migratable to AudioWorklet).
- No tracking of corrected errors or learned vocabulary yet.
- First-turn latency includes model load (~5–15 s cold).

## Related work

See [RESEARCH.md](RESEARCH.md) (in Spanish) for a survey of similar
open-source language-learning tools: FreeLingo, Sotto, Mimora, and others.