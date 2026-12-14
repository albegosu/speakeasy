# Research: herramientas similares de tutoría de idiomas con IA

Investigación realizada el 2026-12-14. Foco: open source / gratis, práctica
conversacional por voz, y qué tiene sentido aprender de ellas para este
prototipo. Datos de GitHub verificados vía API el mismo día.

## 1. Competidores directos (conversación por voz, self-hosted)

### FreeLingo — artcc/freelingo ⭐ el más completo
- ⭐ 365 · 94 forks · AGPL-3.0 · Python+TypeScript · activo (push 2026-12-10)
- Stack: Next.js 16 + FastAPI + PostgreSQL 16 + Redis 7, Docker Compose.
- **LLM: soporta Ollama** (también OpenAI, Anthropic, DeepSeek). Aquí está la
  validación de nuestro enfoque: la combinación Ollama + tutor de idiomas
  existe y es la opción "privada" por defecto de la plataforma open source
  más seria de este nicho.
- Voz: TTS local con **Kokoro-FastAPI** (o OpenAI/Gemini); STT con
  **faster-whisper** local (o API OpenAI). El compose por defecto asume GPU
  NVIDIA; hay imágenes CPU.
- Funcionalidad: curriculum A1–C2 con quiz de placement, lecciones
  generadas, memorias del tutor, flashcards SM-2, phrasebook, 50 role-plays
  de voz, juegos (Error Detective…), XP/streaks, tests de nivel.
- Modelo de negocio: cloud freemium gestionado (freelingo.app) + self-host
  libre. Ojo: AGPL y peso de infraestructura (Postgres+Redis+3 contenedores).

### Sotto — affromero/Sotto
- ⭐ 42 · PolyForm Noncommercial (**source-available, NO open source**, sin
  uso comercial) · TypeScript · activo (push 2026-12-13)
- Next.js + Prisma + Postgres; BYOK (Claude/Codex como agentes).
- Idea diferencial: cursos CEFR construidos **a partir de tus propios
  materiales** (notas de trabajo, intereses, situaciones a ensayar).
- "Runs 100% offline" según su README. Interesante conceptualmente, pero
  licencia restrictiva y menos maduro que FreeLingo.

### AI English Conversation Tutor — Yurikada/ai-english-conversation-tutor
- Personal, dev japonés · FastAPI + UI estática en navegador.
- **Lo más parecido conceptualmente a nuestro prototipo**: LLM por Ollama,
  STT con **faster-whisper** local, TTS por edge-tts (requiere red;
  alternativas OpenAI TTS y speechSynthesis del navegador).
- Corrección gramatical estricta con feedback JSON estructurado, sugerencias
  de expresión natural, hints de IPA, SQLite para resúmenes.
- Sin estrellas relevantes, pero buen cantera de ideas (feedback JSON,
  confidence del ASR mostrado como tal, no como nota de pronunciación).

### OllamaTutor — tankxiaodi/OllamaTutor
- LLM local vía Ollama, pero **NO es 100% local**: STT requiere AssemblyAI
  (nube, 100 h gratis) y TTS usa Edge/Google/Azure TTS (nube).
- CLI de terminal (portaudio+mpv), turnos que terminan al decir "That's it".
-教材 personalizables (textos de BBC/Engoo como contexto). Útil como
  referencia, no como alternativa local.

### SpeakTosi ai-english-tutor — speaktosi/ai-english-tutor
- ⭐ 1 · MIT · **solo Windows** · teacher con cabeza parlante (MuseTalk),
  voces clonadas, STT y TTS locales; solo el LLM puede ser cloud
  (cualquier endpoint OpenAI-compatible, incluido Ollama local).
- Muy reciente; más producto vitrina que proyecto comunitario.

### SpeaKoach — wzsyyh/SpeaKoach
- ⭐ 9 · MIT · TypeScript · "AI-powered language teacher". Baja actividad
  (último push 2026-07). Sin datos suficientes para recomendarlo.

## 2. Complementarios (no conversación, pero voz local)

### Mimora — vikonix/Mimora
- MIT · Python (PyPI) · **trainer de pronunciación offline** EN/ES.
- Repites frases, nota 0–5 con palabras concretas a mejorar, replay
  comparativo. LLM local genera frases nuevas. 16 GB RAM, sin GPU.
- No es tutor conversacional, pero cubre el ángulo de **pronunciación** que
  nuestro prototipo no tiene. Buen candidato para combinar.

### OpenLingo (dos proyectos con este nombre)
- pretzelai/openlingo: ⭐ 311 · MIT · TypeScript · offline-first estilo
  Duolingo, SRS, foco en gramática/vocabulario, no conversación por voz.
- ItsZale0/openlingo: GPL-3.0, enfocado alemán A0–B2, "vibecoded" con 570+
  tests. Interesante por ingeniería, no por voz.

## 3. Comerciales con capa gratuita (referencia de producto)
- **Speak**: trial 7 días; lecciones + conversación AI + feedback. Suscripción.
- **Loora**: 1 lección completa gratis; correcciones gramaticales y de
  pronunciación dentro del diálogo. Suscripción.
- Conclusión: nada gratuito de verdad; el nicho "gratis + privado + voz"
  sigue cubierto solo por los proyectos de la sección 1.

## 4. Lecturas para este prototipo

1. **El enfoque está validado**: Ollama como motor del tutor es la ruta por
   defecto en FreeLingo (la plataforma open source más completa del nicho).
   Nuestro prototipo es la versión mínima de eso.
2. **faster-whisper > gemma STT para acentos?** El ecosistema local usa
   whisper para STT, no LLMs multimodales. Es el candidato nº 1 si la
   transcripción con acento español falla (Ollama también sirve whisper).
3. **Kokoro-FastAPI** es la alternativa TTS local estándar (OpenAI TTS open
   weights, voces multi-idioma). Phonon va bien en Mac, pero Kokoro es más
   portable si esto acaba en Linux.
4. **Ideas de producto que podemos robar**: logs de correcciones
   (Yurikada/FreeLingo), role-plays por situación (FreeLingo), notas
   de pronunciación 0–5 (Mimora), contextos desde materiales propios (Sotto).
5. **Si algún día quieres la plataforma entera**: FreeLingo self-hosted es
   la opción clara (aunque en Mac el compose tocaría adaptar: imágenes CPU
   y Ollama fuera del compose, igual que apuntamos con `OLLAMA_HOST_URL`).

## 5. Tabla resumen

| Proyecto | Voz local | LLM local | Madurez | Licencia | ¿Sirve como alternativa? |
|---|---|---|---|---|---|
| FreeLingo | ✅ (Kokoro+whisper) | ✅ (Ollama) | Alta (365★) | AGPL-3.0 | Sí, plataforma completa |
| Sotto | parcial | ✅ (BYOK) | Media (42★) | Noncommercial | Solo lectura |
| ai-eng-conversation-tutor | ✅ (whisper) | ✅ (Ollama) | Baja | sin declarar | Ideas, no producto |
| OllamaTutor | ❌ (AssemblyAI) | ✅ | Baja | sin declarar | No (no es offline) |
| SpeakTosi | ✅ (Windows) | opcional | Muy baja (1★) | MIT | No |
| Mimora | ✅ (pronunciación) | ✅ | Media | MIT | Complemento |
| **Nuestro prototipo** | ✅ (Phonon+gemma STT) | ✅ | Prototipo | — | Mínimo, cero deps |
