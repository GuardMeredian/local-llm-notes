#!/usr/bin/env bash
# Запуск/остановка сервера «Диспансер на связи».
#
#   tool/server.sh start [--reset]   — поднять (по умолчанию порт 8090)
#   tool/server.sh stop              — остановить
#   tool/server.sh status            — жив ли
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PORT="${PORT:-8090}"
PIDFILE="$ROOT/.tooling/server.pid"
LOG="$ROOT/.tooling/server.log"

# shellcheck disable=SC1091
source "$ROOT/.tooling/env.sh"

is_running() {
  [[ -f "$PIDFILE" ]] && kill -0 "$(cat "$PIDFILE")" 2>/dev/null
}

case "${1:-start}" in
  start)
    shift || true
    if is_running; then
      echo "Сервер уже запущен (pid $(cat "$PIDFILE"), порт $PORT)"
      exit 0
    fi
    mkdir -p "$ROOT/.tooling"
    cd "$ROOT/server"
    nohup dart run bin/server.dart --port "$PORT" "$@" > "$LOG" 2>&1 < /dev/null &
    echo $! > "$PIDFILE"
    echo "Запускаю сервер на порту $PORT (лог: $LOG)…"
    for _ in $(seq 1 90); do
      if curl -fsS -m 2 "http://localhost:$PORT/api/health" > /dev/null 2>&1; then
        echo "Готов: http://localhost:$PORT"
        exit 0
      fi
      sleep 1
    done
    echo "Сервер не поднялся за 90 с. Последние строки лога:"
    tail -20 "$LOG"
    exit 1
    ;;
  stop)
    if is_running; then
      kill "$(cat "$PIDFILE")" && rm -f "$PIDFILE"
      echo "Остановил"
    else
      echo "Сервер не запущен"
    fi
    ;;
  status)
    if is_running; then
      echo "Работает (pid $(cat "$PIDFILE"))"
      curl -fsS -m 3 "http://localhost:$PORT/api/health" || true
      echo
    else
      echo "Не запущен"
      exit 1
    fi
    ;;
  logs)
    tail -40 "$LOG"
    ;;
  *)
    echo "Использование: $0 {start|stop|status|logs} [--reset]" >&2
    exit 2
    ;;
esac
