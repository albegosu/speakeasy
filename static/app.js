/* English tutor frontend: mic -> STT -> chat (streaming) -> sentence TTS. */
'use strict';

const chatEl = document.getElementById('chat');
const statusEl = document.getElementById('status');
const healthEl = document.getElementById('health');
const micBtn = document.getElementById('micBtn');
const sendBtn = document.getElementById('sendBtn');
const textInput = document.getElementById('textInput');
const levelSel = document.getElementById('level');
const topicSel = document.getElementById('topic');
const voiceSel = document.getElementById('voice');
const autostopChk = document.getElementById('autostop');
const speakChk = document.getElementById('speakReplies');
const audioLogChk = document.getElementById('audioLog');

/* Conversation scenarios: each one puts Rosie in a role. Keyed by <select id="topic">. */
const SCENARIOS = {
  free: null,
  coffee: 'Role-play as a barista at a cozy coffee shop. The student is the customer. Greet them, take their order, ask about size/milk/extras, make small talk, and hand over the drink.',
  restaurant: 'Role-play as a waiter at a restaurant. The student is the customer. Greet, offer the specials, take the order, check how everything is, and bring the bill.',
  interview: 'Role-play as a hiring manager interviewing the student for a job they choose at the start. Ask classic interview questions and react to the answers. Be friendly but professional.',
  travel: 'Role-play helpful locals while the student travels: check-in at an airport or hotel, asking for directions, buying a train ticket. Switch between these mini-scenes as the conversation flows.',
  doctor: 'Role-play a friendly doctor at a check-up. The student is the patient. Ask about symptoms, sleep, diet, and give simple health advice in easy English.',
  phone: 'Role-play a phone conversation (the student cannot see you, so sound like it is over the phone: greet, confirm you can hear well, speak naturally). Pick a scenario the student suggests, e.g. calling a friend or a office.',
  friends: 'Role-play a close friend of the student whom they have not seen in a while. Catch up: ask about their life, work, weekends, and share little stories of your own.',
  work: 'Role-play a colleague in a multinational company: stand-up meetings, planning, small talk before a call, and explaining something simple at work.',
};

let config = { chat_model: 'gemma4:e4b', stt_model: 'gemma4:e4b', tts_model: 'phonon' };
const history = [];            // {role, content}
let state = 'boot';            // boot | idle | listening | transcribing | thinking | speaking
let activeTTS = null;

/* ---------------- session stats ---------------- */

const sessionPill = document.getElementById('sessionPill');
let sessionStart = Date.now();
let sessionWords = 0;
let sessionTurns = 0;

function fmtDuration(ms) {
  const min = Math.round(ms / 60000);
  if (min < 1) return '<1 min';
  if (min < 60) return min + ' min';
  return Math.floor(min / 60) + 'h ' + (min % 60) + 'min';
}

function updateSessionPill() {
  if (!sessionWords && !sessionTurns) { sessionPill.textContent = ''; return; }
  sessionPill.textContent = `⏱ ${fmtDuration(Date.now() - sessionStart)} · ${sessionWords} words · ${sessionTurns} turns`;
}

function countTurn(text) {
  sessionWords += text.trim().split(/\s+/).filter(Boolean).length;
  sessionTurns += 1;
  updateSessionPill();
}

setInterval(updateSessionPill, 30000);

/* ---------------- persistence (localStorage) ---------------- */

const LS_HISTORY = 'englishTutor.history.v1';
const LS_PREFS = 'englishTutor.prefs.v1';
let pendingVoice = '';

function saveHistory() {
  try { localStorage.setItem(LS_HISTORY, JSON.stringify(history.slice(-100))); }
  catch { /* storage full or unavailable */ }
}

function restoreHistory() {
  try {
    const arr = JSON.parse(localStorage.getItem(LS_HISTORY) || '[]');
    if (!Array.isArray(arr)) return;
    for (const m of arr) {
      if (m && (m.role === 'user' || m.role === 'assistant')
          && typeof m.content === 'string' && m.content) {
        history.push({ role: m.role, content: m.content });
        addMessage(m.role, m.content);
      }
    }
  } catch { /* corrupted storage: start fresh */ }
}

function savePrefs() {
  try {
    localStorage.setItem(LS_PREFS, JSON.stringify({
      level: levelSel.value,
      topic: topicSel.value,
      voice: voiceSel.value,
      autostop: autostopChk.checked,
      speak: speakChk.checked,
      audiolog: audioLogChk.checked,
    }));
  } catch { /* ignore */ }
}

function loadPrefs() {
  try {
    const p = JSON.parse(localStorage.getItem(LS_PREFS) || 'null');
    if (!p) return;
    if (p.level) levelSel.value = p.level;
    if (p.topic && [...topicSel.options].some(o => o.value === p.topic)) topicSel.value = p.topic;
    if (p.autostop !== undefined) autostopChk.checked = !!p.autostop;
    if (p.speak !== undefined) speakChk.checked = !!p.speak;
    if (p.audiolog !== undefined) audioLogChk.checked = !!p.audiolog;
    pendingVoice = p.voice || '';
  } catch { /* ignore */ }
}

/* ---------------- UI helpers ---------------- */

const STATUS_TEXT = {
  boot: 'loading…',
  idle: '',
  listening: 'Listening… click the mic again to stop.',
  transcribing: 'Transcribing…',
  thinking: 'Thinking…',
  speaking: 'Speaking… (click the mic to stop)',
};

function setState(next) {
  state = next;
  statusEl.textContent = STATUS_TEXT[next] || '';
  statusEl.className = 'status ' + next;
  micBtn.classList.toggle('recording', next === 'listening');
  micBtn.title = next === 'listening' ? 'Stop recording'
    : next === 'speaking' ? 'Stop the tutor' : 'Talk';
  const canSend = next === 'idle';
  sendBtn.disabled = !canSend;
  textInput.disabled = !canSend;
  micBtn.disabled = !['idle', 'listening', 'speaking'].includes(next);
}

function addMessage(role, text) {
  const div = document.createElement('div');
  div.className = 'msg ' + role;
  const who = document.createElement('div');
  who.className = 'who';
  who.textContent = role === 'user' ? 'You' : 'Tutor';
  const body = document.createElement('div');
  body.className = 'body';
  body.textContent = text;
  div.append(who, body);
  chatEl.append(div);
  chatEl.scrollTop = chatEl.scrollHeight;
  return body;
}

function scrollBottom() { chatEl.scrollTop = chatEl.scrollHeight; }

/* ---------------- boot: config, health, voices ---------------- */

async function boot() {
  loadPrefs();
  try {
    const [cfgRes, healthRes] = await Promise.all([
      fetch('/api/config'), fetch('/api/health'),
    ]);
    if (cfgRes.ok) config = await cfgRes.json();
    const health = await healthRes.json().catch(() => ({}));
    if (health.ok) {
      const missing = [config.chat_model, config.stt_model, config.tts_model]
        .filter(m => m && !health.models.includes(m));
      if (missing.length) {
        healthEl.textContent = `ollama ${health.version} · falta: ${missing.join(', ')}`;
        healthEl.className = 'health bad';
      } else {
        healthEl.textContent = `ollama ${health.version} · modelos listos`;
        healthEl.className = 'health ok';
      }
    } else {
      healthEl.textContent = 'ollama no responde';
      healthEl.className = 'health bad';
    }
  } catch {
    healthEl.textContent = 'servidor no disponible';
    healthEl.className = 'health bad';
  }
  try {
    const r = await fetch('/api/voices');
    if (r.ok) {
      const { voices } = await r.json();
      if (voices && voices.length) {
        voiceSel.innerHTML = '';
        for (const v of voices) {
          const opt = document.createElement('option');
          opt.value = v; opt.textContent = v;
          voiceSel.append(opt);
        }
        if (pendingVoice && voices.includes(pendingVoice)) {
          voiceSel.value = pendingVoice;
        }
      }
    }
  } catch { /* leave the default option */ }
  restoreHistory();
  setState('idle');
  if (!history.length) greet();
}

function systemPrompt() {
  const lines = [
    'You are Rosie, a warm and patient English conversation tutor.',
    `The student's CEFR level is ${levelSel.value}. Adapt your vocabulary and sentence length to it.`,
  ];
  const scenario = SCENARIOS[topicSel.value];
  if (scenario) {
    lines.push(scenario);
    lines.push('Stay in character the whole time; only break character if the student speaks Spanish or seems lost, then guide them back.');
  } else {
    lines.push('Pick an interesting everyday topic and keep the conversation flowing naturally.');
  }
  lines.push(
    'Rules:',
    '- Always reply in English, in plain text only (no markdown, no lists, no emoji: your reply is read aloud).',
    '- Keep replies short: 2 to 4 sentences, ending with one natural question to keep the conversation going.',
    '- If the student makes a grammar or vocabulary mistake, correct it briefly in one short sentence (for example: "By the way, we usually say ..."), then continue naturally. Never repeat the same correction twice.',
    '- Check every message for mistakes before replying: tense, verb forms, prepositions, articles and plurals are the most common ones. Never let a clear mistake pass uncorrected.',
    '- If the student writes in Spanish, reply in English, model the sentence they needed (for example: "In English you would say ...") and invite them to try it aloud.',
    '- Be encouraging, friendly and informal.',
  );
  return lines.join('\n');
}

function buildMessages(extraUser) {
  const msgs = [{ role: 'system', content: systemPrompt() }];
  msgs.push(...history.slice(-20));
  if (extraUser) msgs.push({ role: 'user', content: extraUser });
  return msgs;
}

/* ---------------- microphone recording ---------------- */

let audioCtx = null, processor = null, mediaStream = null;
let chunks = [], sampleRate = 48000;
let recStart = 0, speechMs = 0, silenceMs = 0;

async function startRecording() {
  try {
    mediaStream = await navigator.mediaDevices.getUserMedia({
      audio: { echoCancellation: true, noiseSuppression: true },
    });
  } catch (err) {
    statusEl.textContent = 'micrófono denegado: ' + err.message;
    statusEl.className = 'status error';
    return;
  }
  audioCtx = new AudioContext();
  sampleRate = audioCtx.sampleRate;
  const src = audioCtx.createMediaStreamSource(mediaStream);
  processor = audioCtx.createScriptProcessor(4096, 1, 1);
  chunks = []; speechMs = 0; silenceMs = 0; recStart = performance.now();
  processor.onaudioprocess = (e) => {
    const data = e.inputBuffer.getChannelData(0);
    chunks.push(new Float32Array(data));
    // crude energy VAD (sample every 16 samples)
    let sum = 0, n = 0;
    for (let i = 0; i < data.length; i += 16) { sum += data[i] * data[i]; n++; }
    const rms = Math.sqrt(sum / Math.max(1, n));
    const dt = (4096 / sampleRate) * 1000;
    if (rms > 0.012) { speechMs += dt; silenceMs = 0; } else { silenceMs += dt; }
    const total = performance.now() - recStart;
    if (autostopChk.checked && speechMs > 500 && silenceMs > 1400) stopRecording();
    else if (total > 45000) stopRecording();
  };
  src.connect(processor);
  processor.connect(audioCtx.destination);
  setState('listening');
}

function stopRecording() {
  if (state !== 'listening') return;
  if (processor) processor.disconnect();
  if (mediaStream) mediaStream.getTracks().forEach(t => t.stop());
  if (audioCtx) audioCtx.close();
  processor = null; mediaStream = null; audioCtx = null;
  onAudioStopped();
}

function concatChunks() {
  const total = chunks.reduce((n, c) => n + c.length, 0);
  const all = new Float32Array(total);
  let o = 0;
  for (const c of chunks) { all.set(c, o); o += c.length; }
  chunks = [];
  return all;
}

/* Box-filter resample to 16 kHz mono + 16-bit PCM WAV encoding. */
function encodeWav16k(all, srcRate) {
  const target = 16000;
  const ratio = srcRate / target;
  const outLen = Math.max(1, Math.floor(all.length / ratio));
  const data = new Int16Array(outLen);
  for (let i = 0; i < outLen; i++) {
    const s = Math.floor(i * ratio);
    const e = Math.min(all.length, Math.max(s + 1, Math.floor((i + 1) * ratio)));
    let m = 0;
    for (let j = s; j < e; j++) m += all[j];
    m /= (e - s);
    data[i] = Math.max(-1, Math.min(1, m)) * 32767;
  }
  const buf = new ArrayBuffer(44 + data.length * 2);
  const v = new DataView(buf);
  const tag = (off, str) => { for (let i = 0; i < str.length; i++) v.setUint8(off + i, str.charCodeAt(i)); };
  tag(0, 'RIFF'); v.setUint32(4, 36 + data.length * 2, true); tag(8, 'WAVE');
  tag(12, 'fmt '); v.setUint32(16, 16, true); v.setUint16(20, 1, true);
  v.setUint16(22, 1, true); v.setUint32(24, target, true);
  v.setUint32(28, target * 2, true); v.setUint16(32, 2, true); v.setUint16(34, 16, true);
  tag(36, 'data'); v.setUint32(40, data.length * 2, true);
  new Int16Array(buf, 44).set(data);
  return new Blob([buf], { type: 'audio/wav' });
}

async function onAudioStopped() {
  const samples = concatChunks();
  if (samples.length < sampleRate * 0.4) {   // less than ~0.4 s: ignore
    setState('idle');
    return;
  }
  setState('transcribing');
  const wav = encodeWav16k(samples, sampleRate);
  try {
    const fd = new FormData();
    fd.append('model', config.stt_model);
    fd.append('file', wav, 'audio.wav');
    const r = await fetch('/api/transcribe', { method: 'POST', body: fd });
    const raw = await r.text();
    let text = '';
    try { text = JSON.parse(raw).text || ''; } catch { text = raw; }
    text = text.trim();
    if (!r.ok) throw new Error(text || 'transcription failed');
    if (!text) {
      setState('idle');
      statusEl.textContent = 'No entendi nada, inténtalo de nuevo.';
      statusEl.className = 'status error';
      return;
    }
    if (audioLogChk.checked) {
      // fire-and-forget: build the offline STT eval corpus from real practice
      fetch('/api/corpus?text=' + encodeURIComponent(text), { method: 'POST', body: wav })
        .catch(() => {});
    }
    addMessage('user', text);
    history.push({ role: 'user', content: text });
    saveHistory();
    countTurn(text);
    await sendTurn();
  } catch (err) {
    statusEl.textContent = 'Error: ' + err.message;
    statusEl.className = 'status error';
    setState('idle');
  }
}

/* ---------------- corrections highlighting ("subtitles") ---------------- */

/* Rosie corrects mistakes with formulas like "By the way, we usually say ...".
   Wrap those sentences in a highlighted span so the student spots them fast. */
const CORRECTION_RE = /\b(by the way|we (?:usually |normally |actually )?say|we'?d say|you (?:could|can|might|would) (?:say|use|put)|more natural|the (?:correct|natural) way|it(?:'s| is) better to say|i(?:'d| would) (?:say|use)|remember[,:]?\s)/i;

function renderWithCorrections(bodyEl, text) {
  bodyEl.textContent = '';
  // split keeping sentence terminators attached
  const parts = text.split(/(?<=[.!?])\s+/);
  for (const part of parts) {
    if (CORRECTION_RE.test(part)) {
      const span = document.createElement('span');
      span.className = 'correction';
      span.title = 'Correction';
      span.textContent = part + ' ';
      bodyEl.append(span);
    } else {
      bodyEl.append(document.createTextNode(part + ' '));
    }
  }
}

/* ---------------- chat turn (streaming) ---------------- */

async function sendTurn() {
  const bodyEl = addMessage('assistant', '');
  setState('thinking');
  let full = '';
  const tts = new SentenceTTS();
  activeTTS = tts;
  try {
    const r = await fetch('/api/chat', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ messages: buildMessages() }),
    });
    if (!r.ok || !r.body) {
      const j = await r.json().catch(() => ({}));
      throw new Error(j.error || 'chat failed (' + r.status + ')');
    }
    const reader = r.body.getReader();
    const dec = new TextDecoder();
    let buf = '';
    for (;;) {
      const { done, value } = await reader.read();
      if (done) break;
      buf += dec.decode(value, { stream: true });
      let nl;
      while ((nl = buf.indexOf('\n')) >= 0) {
        const line = buf.slice(0, nl).trim();
        buf = buf.slice(nl + 1);
        if (!line.startsWith('data:')) continue;
        try {
          const payload = JSON.parse(line.slice(5).trim());
          const delta = payload.choices && payload.choices[0]
            && payload.choices[0].delta && payload.choices[0].delta.content;
          if (delta) {
            full += delta;
            bodyEl.textContent = full;
            scrollBottom();
            tts.feed(delta);
          }
        } catch { /* tolerate partial or invalid frames */ }
      }
    }
    tts.flush();
    renderWithCorrections(bodyEl, full);
    scrollBottom();
    history.push({ role: 'assistant', content: full });
    saveHistory();
  } catch (err) {
    statusEl.textContent = 'Error: ' + err.message;
    statusEl.className = 'status error';
    setState('idle');
    return;
  }
  if (speakChk.checked && full) {
    setState('speaking');
    await tts.chain.then(() => {
      setState('idle');
      activeTTS = null;
    });
  } else {
    setState('idle');
  }
}

/* ---------------- sentence-by-sentence TTS playback ---------------- */

class SentenceTTS {
  constructor() {
    this.buffer = '';
    this.chain = Promise.resolve();
    this.current = null;
    this.generation = 0;
  }

  feed(delta) {
    this.buffer += delta;
    for (;;) {
      // hard-split oversized buffers at the last space
      if (this.buffer.length > 220) {
        let cut = this.buffer.lastIndexOf(' ');
        if (cut <= 0) cut = 220;
        this.enqueue(this.buffer.slice(0, cut + 1));
        this.buffer = this.buffer.slice(cut + 1);
        continue;
      }
      // otherwise cut at the next sentence end
      const idx = this.buffer.search(/[.!?…]/);
      if (idx < 0) break;
      const end = idx + 1;
      this.enqueue(this.buffer.slice(0, end));
      this.buffer = this.buffer.slice(end);
    }
  }

  enqueue(text) {
    const t = text.trim();
    if (!t) return;
    this.chain = this.chain.then(() => this.speak(t)).catch(() => {});
  }

  speak(text) {
    const gen = this.generation;
    return fetch('/api/speak', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ text, voice: voiceSel.value || 'default' }),
    }).then((r) => {
      if (!r.ok) throw new Error('tts failed (' + r.status + ')');
      return r.blob();
    }).then((blob) => {
      if (gen !== this.generation) return;   // stopped while fetching
      return new Promise((resolve) => {
      const url = URL.createObjectURL(blob);
      const audio = new Audio(url);
      this.current = audio;
      const done = () => {
        URL.revokeObjectURL(url);
        if (this.current === audio) this.current = null;
        resolve();
      };
      audio.addEventListener('ended', done);
      audio.addEventListener('error', done);
      audio.play().catch(done);
      });
    });
  }

  flush() {
    const rest = this.buffer;
    this.buffer = '';
    this.enqueue(rest);
  }

  stop() {
    this.generation++;
    this.buffer = '';
    this.chain = Promise.resolve();
    if (this.current) {
      this.current.pause();
      this.current = null;
    }
  }
}

/* ---------------- initial greeting (no TTS: autoplay blocked) ---------------- */

async function greet() {
  const bodyEl = addMessage('assistant', '');
  setState('thinking');
  let full = '';
  try {
    const r = await fetch('/api/chat', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        messages: buildMessages('(Greet me briefly and ask your first question about the topic.)'),
      }),
    });
    if (!r.ok || !r.body) {
      const j = await r.json().catch(() => ({}));
      throw new Error(j.error || 'chat failed (' + r.status + ')');
    }
    const reader = r.body.getReader();
    const dec = new TextDecoder();
    let buf = '';
    for (;;) {
      const { done, value } = await reader.read();
      if (done) break;
      buf += dec.decode(value, { stream: true });
      let nl;
      while ((nl = buf.indexOf('\n')) >= 0) {
        const line = buf.slice(0, nl).trim();
        buf = buf.slice(nl + 1);
        if (!line.startsWith('data:')) continue;
        try {
          const payload = JSON.parse(line.slice(5).trim());
          const delta = payload.choices && payload.choices[0]
            && payload.choices[0].delta && payload.choices[0].delta.content;
          if (delta) { full += delta; bodyEl.textContent = full; scrollBottom(); }
        } catch { /* tolerate partial or invalid frames */ }
      }
    }
    if (full) {
      history.push({ role: 'assistant', content: full });
      saveHistory();
    }
    setState('idle');
  } catch (err) {
    statusEl.textContent = 'Error: ' + err.message;
    statusEl.className = 'status error';
    setState('idle');
  }
}

/* ---------------- events ---------------- */

micBtn.addEventListener('click', () => {
  if (state === 'idle') startRecording();
  else if (state === 'listening') stopRecording();
  else if (state === 'speaking') {
    if (activeTTS) activeTTS.stop();
    setState('idle');
  }
});

function sendTyped() {
  const text = textInput.value.trim();
  if (!text || state !== 'idle') return;
  addMessage('user', text);
  history.push({ role: 'user', content: text });
  countTurn(text);
  textInput.value = '';
  textInput.style.height = '';
  sendTurn();
}

sendBtn.addEventListener('click', sendTyped);
textInput.addEventListener('keydown', (e) => {
  if (e.key === 'Enter' && !e.shiftKey) {
    e.preventDefault();
    sendTyped();
  }
});
textInput.addEventListener('input', () => {
  textInput.style.height = 'auto';
  textInput.style.height = Math.min(textInput.scrollHeight, 140) + 'px';
});

/* ---------------- new conversation + prefs persistence ---------------- */

function newChat() {
  if (activeTTS) activeTTS.stop();
  activeTTS = null;
  history.length = 0;
  try { localStorage.removeItem(LS_HISTORY); } catch { /* ignore */ }
  chatEl.innerHTML = '';
  setState('idle');
  greet();
}

document.getElementById('newChatBtn').addEventListener('click', () => {
  if (state === 'thinking' || state === 'transcribing') return;
  const summary = sessionTurns
    ? `Session so far: ${fmtDuration(Date.now() - sessionStart)}, ${sessionWords} words spoken, ${sessionTurns} exchanges.\n\n`
    : '';
  if (!history.length || confirm(summary + 'Start a new conversation? The current one will be deleted.')) {
    newChat();
    sessionStart = Date.now(); sessionWords = 0; sessionTurns = 0;
    updateSessionPill();
  }
});

/* ---------------- global hotkey bridge (⌥Space from the menu bar app) ---- */

window.__pushToTalk = () => {
  if (state === 'idle') startRecording();
  else if (state === 'listening') stopRecording();
  else if (state === 'speaking') {
    if (activeTTS) activeTTS.stop();
    setState('idle');
  }
};

for (const el of [levelSel, topicSel, voiceSel, autostopChk, speakChk, audioLogChk]) {
  el.addEventListener('change', savePrefs);
}

boot();

