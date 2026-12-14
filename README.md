# SpeakEasy — local voice English conversation with Ollama

![SpeakEasy icon](assets/app-icon.png)

*App icon glyph: [Material Design Icons](https://pictogrammers.com/library/mdi/) (Apache 2.0), sourced via [Iconify](https://iconify.design).*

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

### Menu bar app (recommended)

A native macOS menu bar app (`SpeakEasy.app`) that manages everything:
shows server status (mic icon: green = session active, white = starting,
gray = off), starts/stops the server, keeps the models warm during your
session, and opens the tutor in its own window.

```bash
bash macos/build.sh              # build SpeakEasy.app (needs swiftc, no Xcode)
./install-autostart.sh install   # start it at login (launchd LaunchAgent)
./install-autostart.sh status    # check | uninstall → remove autostart
```

Or download `SpeakEasy.dmg` from [Releases](https://github.com/albegosu/speakeasy/releases),
drag it to Applications, and launch it. The app is ad-hoc signed, so the
first launch may need a right-click → Open.

**⌥Space** anywhere on the keyboard toggles the microphone (start / stop
recording, or cut the tutor mid-sentence) — no need to focus the window.

The first time you open the tutor window, macOS will ask for microphone
permission — grant it once.

### Plain server

```bash
python3 server.py          # http://localhost:8765
```

Or `./start.sh`, which checks Ollama (running, version, models), starts
the server and opens the browser.

Optional environment variables: `PORT`, `OLLAMA_HOST_URL`, `CHAT_MODEL`,
`STT_MODEL`, `TTS_MODEL`.

## Usage

1. Open http://localhost:8765 and grant microphone permission.
2. Pick a level (A1–C1), a **scenario** and a voice; the tutor greets you.
   Scenarios put the tutor in a role: ordering a coffee, job interview,
   doctor's visit, phone call, meeting friends…
3. Press 🎙️ (or **⌥Space**) and speak; recording stops automatically after
   a pause (auto-stop) or when you press it again. You can also type.
4. The reply streams in as it is generated and is spoken sentence by
   sentence (first sentence in ~1–2 s). Pressing 🎙️ while it talks cuts
   the audio. Grammar corrections in the reply are highlighted.
5. The header pill tracks your session: time, words spoken and exchanges.
   «✧ new chat» shows the summary before clearing.

## Persistence (localStorage)

- History (last 100 messages) and preferences (level, topic, voice,
  auto-stop, speak replies) are stored in the browser's `localStorage`
  (`englishTutor.history.v1` / `englishTutor.prefs.v1`).
- Reloading restores the conversation without repeating the greeting.
- «✧ new chat» clears the history and starts over (asks for confirmation).
- The model only sees the last 20 messages as context.

## Architecture

- `macos/` — Swift menu bar app (NSStatusItem + WKWebView), built with
  `swiftc`; no Xcode project. It owns the server lifecycle and grants
  microphone permission to the web view.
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

## Evals

Reproducible quality checks (stdlib only, no mic needed):

```bash
python3 evals/run_tutor.py    # probes Rosie: error recall, false positives,
                              # Spanish handling, CEFR, scenarios, format
python3 evals/run_stt.py      # phonon-synthesized scripts → STT word error rate
```

See [evals/README.md](evals/README.md) for the baseline scores and findings.

## Related work

See [RESEARCH.md](RESEARCH.md) (in Spanish) for a survey of similar
open-source language-learning tools: FreeLingo, Sotto, Mimora, and others.