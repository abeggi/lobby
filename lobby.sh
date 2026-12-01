#!/usr/bin/env bash
set -euo pipefail

APP_DIR="$(cd "$(dirname "$0")" && pwd)"
PIDFILE="$APP_DIR/.lobby.pid"
UVICORN="$APP_DIR/.venv/bin/uvicorn"
SERVICE_NAME="${LOBBY_SERVICE:-lobby}"

# Carica .env se esiste
if [ -f "$APP_DIR/.env" ]; then
    set -a
    # shellcheck disable=SC1090,SC1091
    if ! source "$APP_DIR/.env" 2>/dev/null; then
        echo "warning: impossibile leggere $APP_DIR/.env" >&2
    fi
    set +a
fi

PORT="${LOBBY_PORT:-8080}"
HOST="${LOBBY_HOST:-0.0.0.0}"

# ── Systemd ───────────────────────────────────────────────────────────────
# Se il servizio è installato, systemctl è l'unica fonte di verità: il PID
# file può puntare a un processo vecchio (es. dopo un restart automatico).
has_systemd_unit() {
    command -v systemctl >/dev/null 2>&1 || return 1
    systemctl cat "$SERVICE_NAME" >/dev/null 2>&1
}

service_active() {
    has_systemd_unit && systemctl is-active --quiet "$SERVICE_NAME"
}

service_pid() {
    systemctl show -p MainPID --value "$SERVICE_NAME" 2>/dev/null || true
}

unit_port() {
    systemctl cat "$SERVICE_NAME" 2>/dev/null \
        | sed -n 's/.*--port[= ]\([0-9]\{1,\}\).*/\1/p' \
        | head -n1
}

# ── PID file (avvio standalone) ───────────────────────────────────────────
pid_alive() {
    [ -f "$PIDFILE" ] || return 1
    local pid
    pid="$(cat "$PIDFILE" 2>/dev/null || true)"
    [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null
}

require_venv() {
    if [ ! -x "$UVICORN" ]; then
        echo "venv not found — run: python3 -m venv .venv && .venv/bin/pip install -r requirements.txt"
        exit 1
    fi
}

start_standalone() {
    require_venv
    if pid_alive; then
        echo "lobby is already running (PID $(cat "$PIDFILE"))"
        exit 1
    fi
    # PID file ormai obsoleto (processo morto): rimuovilo prima di partire
    rm -f "$PIDFILE"
    echo "starting lobby on $HOST:$PORT ..."
    cd "$APP_DIR"
    nohup "$UVICORN" main:app --host "$HOST" --port "$PORT" > "$APP_DIR/.lobby.log" 2>&1 &
    echo "$!" > "$PIDFILE"
    sleep 1
    if pid_alive; then
        echo "lobby started (PID $(cat "$PIDFILE"))"
    else
        echo "lobby failed to start — check .lobby.log"
        rm -f "$PIDFILE"
        exit 1
    fi
}

stop_standalone() {
    if pid_alive; then
        local pid
        pid="$(cat "$PIDFILE")"
        echo "stopping lobby (PID $pid) ..."
        kill "$pid" 2>/dev/null || true
        sleep 1
        if kill -0 "$pid" 2>/dev/null; then
            echo "forcing stop ..."
            kill -9 "$pid" 2>/dev/null || true
        fi
        rm -f "$PIDFILE"
        return 0
    fi
    rm -f "$PIDFILE"
    return 1
}

# ── Comandi ───────────────────────────────────────────────────────────────
start() {
    if has_systemd_unit; then
        if service_active; then
            echo "lobby is already running (systemd: $SERVICE_NAME, PID $(service_pid))"
            exit 1
        fi
        local uport
        uport="$(unit_port)"
        if [ -n "$uport" ] && [ "$uport" != "$PORT" ]; then
            echo "warning: systemd usa la porta $uport, .env dice $PORT (reinstalla il servizio per allinearle)" >&2
        fi
        echo "starting lobby via systemd ($SERVICE_NAME) ..."
        systemctl start "$SERVICE_NAME"
        echo "lobby started (systemd: $SERVICE_NAME, PID $(service_pid))"
        return 0
    fi
    start_standalone
}

stop() {
    local stopped=0
    if service_active; then
        echo "stopping lobby (systemd: $SERVICE_NAME) ..."
        systemctl stop "$SERVICE_NAME"
        stopped=1
    fi
    # Eventuale processo standalone/orfano non gestito da systemd
    if stop_standalone; then
        stopped=1
    fi
    if [ "$stopped" -eq 1 ]; then
        echo "lobby stopped"
    else
        echo "lobby is not running"
    fi
}

restart() {
    if has_systemd_unit; then
        if ! service_active; then
            start
            return 0
        fi
        echo "restarting lobby via systemd ($SERVICE_NAME) ..."
        systemctl restart "$SERVICE_NAME"
        echo "lobby restarted (systemd: $SERVICE_NAME, PID $(service_pid))"
        return 0
    fi
    stop
    start
}

status() {
    if has_systemd_unit; then
        if service_active; then
            echo "lobby is running (systemd: $SERVICE_NAME, PID $(service_pid)) on port ${PORT}"
        else
            echo "lobby is not running (systemd: $SERVICE_NAME installed but inactive)"
        fi
        if pid_alive; then
            echo "warning: processo standalone attivo (PID $(cat "$PIDFILE")) — esegui '$0 stop' per fermarlo" >&2
        fi
        return 0
    fi
    if pid_alive; then
        echo "lobby is running (PID $(cat "$PIDFILE")) on $HOST:$PORT"
    else
        echo "lobby is not running"
    fi
}

case "${1:-}" in
    start)   start ;;
    stop)    stop ;;
    restart) restart ;;
    status)  status ;;
    *)
        echo "usage: $0 {start|stop|restart|status}"
        exit 2
        ;;
esac
