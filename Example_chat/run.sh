#!/usr/bin/env bash
# Оркестрация демо-чата: Centrifugo + FastAPI + Vite.
#
#   ./run.sh up        — поднять всё (идемпотентно)
#   ./run.sh down      — остановить процессы, запущенные этим скриптом
#   ./run.sh status    — что живёт, что нет
#   ./run.sh logs api  — хвост лога (api | centrifugo | web)
#   ./run.sh reset     — удалить SQLite-файл (данные пересоздадутся сидами)
#   ./run.sh test      — e2e-проверка REST + WebSocket
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RUN="$ROOT/.run"
LOG="$RUN/logs"
mkdir -p "$RUN" "$LOG"

API_PORT="${API_PORT:-8642}"
WEB_PORT="${WEB_PORT:-5199}"
CF_PORT="${CF_PORT:-3000}"
VENV="$ROOT/backend/.venv/bin"

# ------------------------------------------------------------------ helpers
alive() {            # alive <name> <cmd-fragment>
  local pidfile="$RUN/$1.pid" match="$2"
  [ -f "$pidfile" ] || return 1
  local pid; pid="$(cat "$pidfile" 2>/dev/null)"
  [ -n "$pid" ] && [ -d "/proc/$pid" ] && grep -qa "$match" "/proc/$pid/cmdline" 2>/dev/null
}

start_one() {        # start_one <name> <match> <workdir> <cmd...>
  local name="$1" match="$2" dir="$3"; shift 3
  if alive "$name" "$match"; then
    printf '  %-11s уже запущен (pid %s)\n' "$name" "$(cat "$RUN/$name.pid")"
    return 0
  fi
  # setsid + </dev/null + перенаправление всех трёх потоков: процесс полностью
  # отвязывается от терминала, а его pid пишется изнутри (setsid может форкаться)
  setsid env -C "$dir" sh -c 'echo $$ > "$1"; shift; exec "$@"' _ "$RUN/$name.pid" "$@" \
    </dev/null >"$LOG/$name.log" 2>&1 &
  printf '  %-11s стартует…\n' "$name"
}

stop_one() {
  local name="$1" match="$2"
  if alive "$name" "$match"; then
    local pid; pid="$(cat "$RUN/$name.pid")"
    # процесс запущен через setsid → можно снять всё дерево разом
    kill -TERM -- "-$pid" 2>/dev/null || kill -TERM "$pid" 2>/dev/null
    printf '  %-11s остановлен\n' "$name"
  else
    printf '  %-11s не запущен\n' "$name"
  fi
  rm -f "$RUN/$name.pid"
}

wait_http() {        # wait_http <url> <seconds>
  local url="$1" secs="${2:-15}" i=0
  while [ "$i" -lt "$((secs * 4))" ]; do
    curl -fs -m 1 "$url" >/dev/null 2>&1 && return 0
    sleep 0.25; i=$((i + 1))
  done
  return 1
}

bootstrap() {
  if [ ! -x "$VENV/uvicorn" ]; then
    echo "== создаю python-venv и ставлю зависимости =="
    python3 -m venv "$ROOT/backend/.venv"
    "$VENV/pip" install -q --upgrade pip
    "$VENV/pip" install -q -r "$ROOT/backend/requirements.txt"
  fi
  if [ ! -d "$ROOT/frontend/node_modules" ]; then
    echo "== ставлю зависимости фронтенда (npm install) =="
    ( cd "$ROOT/frontend" && npm install --silent )
  fi
  if [ ! -x "$ROOT/bin/centrifugo" ]; then
    cat <<'MSG'
!! нет bin/centrifugo — скачайте бинарник:
   mkdir -p bin && curl -sL -o /tmp/cf.tgz \
     https://github.com/centrifugal/centrifugo/releases/download/v6.10.5/centrifugo_6.10.5_linux_amd64.tar.gz
   tar -xzf /tmp/cf.tgz -C bin centrifugo && chmod +x bin/centrifugo
MSG
    exit 1
  fi
}

# -------------------------------------------------------------------- actions
case "${1:-up}" in
  up)
    bootstrap
    echo "== запуск =="
    start_one centrifugo "centrifugo" "$ROOT" "$ROOT/bin/centrifugo" -c "$ROOT/centrifugo/config.json"
    start_one api "uvicorn" "$ROOT/backend" "$VENV/uvicorn" app.main:app --host 127.0.0.1 --port "$API_PORT"
    start_one web "npm" "$ROOT/frontend" npm run dev -- --port "$WEB_PORT" --strictPort

    if wait_http "http://127.0.0.1:$CF_PORT/health" 15; then echo "  centrifugo  http://127.0.0.1:$CF_PORT  OK"
    else echo "  centrifugo  НЕ ОТВЕЧАЕТ → $LOG/centrifugo.log"; fi
    if wait_http "http://127.0.0.1:$API_PORT/api/health" 30; then echo "  api         http://127.0.0.1:$API_PORT/api/docs  OK"
    else echo "  api         НЕ ОТВЕЧАЕТ → $LOG/api.log"; fi
    if wait_http "http://127.0.0.1:$WEB_PORT/" 90; then echo "  web         http://127.0.0.1:$WEB_PORT  OK"
    else echo "  web         НЕ ОТВЕЧАЕТ → $LOG/web.log"; fi
    echo
    echo "  → http://127.0.0.1:$WEB_PORT   (вход: admin / admin123)"
    ;;

  down)
    echo "== остановка =="
    stop_one web "npm"
    stop_one api "uvicorn"
    stop_one centrifugo "centrifugo"
    ;;

  status)
    for pair in "centrifugo:centrifugo" "api:uvicorn" "web:npm"; do
      name="${pair%%:*}"; match="${pair#*:}"
      if alive "$name" "$match"
      then echo "  $name: запущен (pid $(cat "$RUN/$name.pid"))"
      else echo "  $name: остановлен"; fi
    done
    ;;

  logs)
    tail -n 80 -f "$LOG/${2:-api}.log"
    ;;

  reset)
    rm -f "$ROOT/backend/data/chat.db" "$ROOT/backend/data/chat.db-wal" "$ROOT/backend/data/chat.db-shm"
    echo "  база удалена — при следующем старте данные будут засеяны заново"
    ;;

  test)
    ( cd "$ROOT/backend" && "$VENV/python" tests/e2e_ws.py )
    ;;

  *)
    echo "использование: ./run.sh {up|down|status|logs [api|centrifugo|web]|reset|test}"
    exit 1
    ;;
esac
