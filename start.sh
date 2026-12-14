#!/usr/bin/env bash
# english-tutor — one-command start.
# Checks Ollama (running, version, models), starts the server, opens the browser.
set -euo pipefail

cd "$(dirname "$0")"

PORT="${PORT:-8765}"
OLLAMA_HOST_URL="${OLLAMA_HOST_URL:-http://localhost:11434}"
CHAT_MODEL="${CHAT_MODEL:-gemma4:e4b}"
TTS_MODEL="${TTS_MODEL:-phonon}"
MIN_OLLAMA="0.40.12"

log()  { printf '\033[36m[tutor]\033[0m %s\n' "$*"; }
warn() { printf '\033[33m[tutor]\033[0m %s\n' "$*"; }
die()  { printf '\033[31m[tutor]\033[0m %s\n' "$*" >&2; exit 1; }

# --- 1. Ollama installed? ---------------------------------------------------
OLLAMA_BIN=""
for c in ollama /Applications/Ollama.app/Contents/Resources/ollama /opt/homebrew/bin/ollama /usr/local/bin/ollama; do
    if command -v "$c" >/dev/null 2>&1; then OLLAMA_BIN="$c"; break; fi
done
[ -n "$OLLAMA_BIN" ] || die "Ollama no está instalado. Descárgalo de https://ollama.com/download y vuelve a ejecutar ./start.sh"

# --- 2. Ollama server running? (start the app if not) ------------------------
if ! curl -sf "$OLLAMA_HOST_URL/api/version" >/dev/null 2>&1; then
    log "Ollama no responde en $OLLAMA_HOST_URL — intentando iniciar la app…"
    open -a Ollama 2>/dev/null || true
    for _ in $(seq 1 30); do
        sleep 1
        curl -sf "$OLLAMA_HOST_URL/api/version" >/dev/null 2>&1 && break
    done
fi
curl -sf "$OLLAMA_HOST_URL/api/version" >/dev/null 2>&1 \
    || die "El servidor de Ollama no arranca. Abre la app Ollama manualmente y reintenta."

VERSION=$(curl -sf "$OLLAMA_HOST_URL/api/version" | sed -n 's/.*"version":"\([^"]*\)".*/\1/p')
log "Ollama $VERSION OK"

# --- 3. Version check (soft) -------------------------------------------------
version_ge() { [ "$(printf '%s\n%s' "$1" "$2" | sort -V | head -n1)" = "$2" ]; }
if ! version_ge "$VERSION" "$MIN_OLLAMA"; then
    warn "Se recomienda Ollama ≥ $MIN_OLLAMA (tienes $VERSION). El STT podría no funcionar."
    warn "Actualiza desde https://ollama.com/download — continuo igualmente."
fi

# --- 4. Models present? (pull if missing, asking first) ----------------------
MODELS=$("$OLLAMA_BIN" list 2>/dev/null || true)
for m in "$CHAT_MODEL" "$TTS_MODEL"; do
    if ! printf '%s\n' "$MODELS" | grep -q "^${m}[:[:space:]]"; then
        warn "Falta el modelo '$m'."
        printf '¿Descargarlo ahora? (primera vez: varios GB) [s/N] '
        read -r ans
        case "$ans" in
            s|S|y|Y) "$OLLAMA_BIN" pull "$m" || die "No se pudo descargar '$m'." ;;
            *) die "Sin '$m' el tutor no funciona. Ejecuta: $OLLAMA_BIN pull $m" ;;
        esac
    fi
done
log "Modelos OK ($CHAT_MODEL + $TTS_MODEL)"

# --- 5. Server already running? ----------------------------------------------
if curl -sf "http://localhost:$PORT/api/health" >/dev/null 2>&1; then
    log "El tutor ya está corriendo en http://localhost:$PORT"
else
    log "Arrancando el servidor en http://localhost:$PORT …"
    nohup python3 server.py > /tmp/english-tutor.log 2>&1 &
    SERVER_PID=$!
    for _ in $(seq 1 10); do
        sleep 0.5
        curl -sf "http://localhost:$PORT/api/health" >/dev/null 2>&1 && break
        kill -0 "$SERVER_PID" 2>/dev/null || die "El servidor murió — mira /tmp/english-tutor.log"
    done
    curl -sf "http://localhost:$PORT/api/health" >/dev/null 2>&1 \
        || die "El servidor no responde — mira /tmp/english-tutor.log"
    log "Servidor arriba (PID $SERVER_PID, log: /tmp/english-tutor.log)"
fi

# --- 6. Open the browser ------------------------------------------------------
if command -v open >/dev/null 2>&1; then
    open "http://localhost:$PORT"
    log "Navegador abierto. ¡A practicar! (Ctrl+C aquí no lo Para el servidor; para pararlo: pkill -f 'python3 server.py')"
else
    log "Abre http://localhost:$PORT en tu navegador."
fi