# Evals — reproducible quality checks for SpeakEasy

Two zero-dependency (stdlib only) eval scripts, inspired by Ramiro's
"same scripts, scored the same way" approach. Both run while you sleep —
no microphone, no cloud.

## `run_tutor.py` — Rosie the tutor, by text

Probes the chat model with scripted student messages and scores replies:

| Group | What it checks |
|---|---|
| A. Error recall | Known grammar mistakes (past tense, 3rd-person -s, "more better"…) must be corrected |
| B. False positives | Correct sentences must NOT be "corrected" (inventing errors is the worst failure) |
| C. Spanish handling | Spanish input → English reply + modeling the sentence + invitation to try |
| D. CEFR adherence | A1 replies must be shorter than C1 replies for the same prompt |
| E. Scenarios | The tutor stays in character (barista role-play) |
| F. Format | Plain text (it's read aloud), ≤6 sentences, ends properly |

```bash
python3 evals/run_tutor.py [--model gemma4:e4b]     # ~80 s, 27 model calls
```

### Baseline results (gemma4:e4b, 2026-12-14)

| Group | Score |
|---|---|
| A. Error recall | 7/8 (88%) |
| B. No false positives | 6/6 (100%) |
| C. Spanish handling | 4/4 (100%) |
| D. CEFR adherence | ✓ (A1=35 words vs C1=58) |
| E. Scenarios | 2/2 (100%) |
| F. Format | 26/26 (100%) |

Findings that led to prompt changes (v0.1.0 → current):

- **Correction recall was non-deterministic** (~75%): the model sometimes
  let "I go to the cinema yesterday" pass. Fixed by adding an explicit
  rule: *check every message for mistakes before replying*. → 88%.
- **Spanish handling looked broken (25%)** but was actually fine: Rosie
  models the sentence ("You could say, 'Today I went…'") without saying
  the words "try in English". Prompt now requires modeling + invitation;
  the scorer accepts both patterns. → 100%.

## `run_stt.py` — speech-to-text, synthesized voice

Reads `scripts.md` (20 English sentences with classic traps: minimal
pairs, numbers, names), synthesizes each with phonon (TTS), transcribes
with the STT model and reports word error rate (Levenshtein on words).

```bash
python3 evals/run_stt.py [--model gemma4:e4b] [--voice default]   # ~10 s
```

### Baseline results (gemma4:e4b on phonon speech, 2026-12-14)

WER **7.3%** (14 errors / 193 words), 14/20 scripts perfect, ~7 s total.

Error taxonomy (this is where it gets interesting):

- **Number normalization** (not real errors): "eight"→"8", "forty-five"→"45".
  The model writes digits; the scorer compares words. Cosmetic.
- **Real semantic errors** — times and plurals:
  - "ten to five" → "10:05" (should be 4:50 — *wrong time*)
  - "half past seven" → "6:30 past 7" (garbled)
  - "nephews" → "nephew" (singular/plural lost — matters for tutoring!)

### Caveats

- This is a **clean-speech baseline**: phonon is a studio voice. It does
  not measure *your* accent — that needs real audio (next step: log mic
  WAVs during practice and re-run the scorer over them with
  `--model gemma4:e4b` vs a whisper build).
- WER counts every substitution; for tutoring, tense/plural errors matter
  more than punctuation. Weight if needed.

## Real-audio corpus (passive logging)

With **log audio** enabled (default), every voice clip you record during
practice is saved locally to `evals/corpus/` (gitignored):

- `<stamp>.wav` — your recording, 16 kHz mono
- `<stamp>.txt` — what the STT heard

To turn a clip into eval data, review the `.txt` and save the *correct*
sentence as `<stamp>.gold.txt`. Then:

```bash
python3 evals/run_stt.py --corpus evals/corpus          # gemma on YOUR accent
python3 evals/run_stt.py --corpus evals/corpus --model whisper   # when whisper exists
```

Clips without a `.gold.txt` are skipped (counted as "awaiting review").