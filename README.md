# English Tutor — Ollama speech prototype

Conversación por voz con un profesor de inglés, 100% local: micrófono →
speech-to-text → chat (streaming) → text-to-speech frase a frase.

## Stack

| Pieza | Modelo | Endpoint Ollama |
|---|---|---|
| Tutor (chat) | `gemma4:e4b` | `/v1/chat/completions` (SSE) |
| Transcripción (STT) | `gemma4:e4b` | `/v1/audio/transcriptions` |
| Voz (TTS) | `phonon` (37 voces) | `/v1/audio/speech` |

Un solo modelo de chat/STT en memoria + phonon (~150 MB). Requiere
Ollama ≥ 0.40.12 (probado con 0.40.22 en macOS / Apple Silicon).

## Ejecutar

```bash
python3 server.py          # http://localhost:8765
```

Variables opcionales: `PORT`, `OLLAMA_HOST_URL`, `CHAT_MODEL`, `STT_MODEL`,
`TTS_MODEL`.

## Uso

1. Abre http://localhost:8765 y concede permiso de micrófono.
2. Elige nivel (A1–C1), tema y voz; la tutora saluda sola.
3. Pulsa el 🎙️ y habla; se para solo tras una pausa (auto-stop) o al
   pulsarlo de nuevo. También puedes escribir.
4. La respuesta se muestra mientras se genera y se habla frase a frase
   (la primera frase suena en ~1–2 s). Pulsar el 🎙️ mientras habla la corta.

## Persistencia (localStorage)

- El historial (últimos 100 mensajes) y las preferencias (nivel, tema, voz,
  auto-stop, speak replies) se guardan en `localStorage` del navegador
  (`englishTutor.history.v1` / `englishTutor.prefs.v1`).
- Al recargar, la conversación se restaura y no hay saludo repetido.
- «✧ new chat» borra el historial y empieza de cero (pide confirmación).
- El modelo solo ve las últimas 20 mensajes como contexto.

## Arquitectura

- `server.py` — servidor stdlib-only: estáticos + proxy a Ollama
  (`/api/chat` pasa el SSE tal cual; `/api/transcribe` y `/api/speak`
  reenvían multipart/JSON). Sin dependencias pip.
- `static/app.js` — grabación con `AudioContext` + `ScriptProcessor`,
  resampleo a 16 kHz mono y WAV 16-bit en el navegador, VAD por energía
  (auto-stop a 1.4 s de silencio), parsing SSE y cola de TTS secuencial
  por frases.
- El servidor escucha solo en `127.0.0.1`.

## Limitaciones conocidas / siguientes pasos

- Sin barge-in real (interrumpir hablando): el micrófono está deshabilitado
  mientras habla; se corta con clic.
- VAD por energía simple; con ruido ambiente puede dispararse o tardar.
- `ScriptProcessorNode` está deprecado (funciona en todos los navegadores;
  migrable a AudioWorklet).
- Sin persistencia de errores/vocabulario ni historial entre sesiones.
- Latencia del primer turno incluye la carga del modelo (~5–15 s en frío).
