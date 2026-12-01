#!/usr/bin/env bash
set -euo pipefail

SERVICE_NAME="lobby"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
SERVICE_FILE="/etc/systemd/system/${SERVICE_NAME}.service"
ENV_FILE="${SCRIPT_DIR}/.env"
RUN_USER="$(id -un)"

# Valori usati dalla unit quando .env non li definisce.
# EnvironmentFile ha precedenza su Environment, quindi .env li sovrascrive.
DEFAULT_HOST="0.0.0.0"
DEFAULT_PORT="8888"

# ── Utils ─────────────────────────────────────────────────────────────────
red()   { printf '\033[31m%s\033[0m\n' "$*"; }
green() { printf '\033[32m%s\033[0m\n' "$*"; }
blue()  { printf '\033[34m%s\033[0m\n' "$*"; }

require_root() {
  if [ "$(id -u)" -ne 0 ]; then
    red "Run with sudo or as root."
    exit 1
  fi
}

require_unit() {
  if [ ! -f "$SERVICE_FILE" ]; then
    red "Service ${SERVICE_NAME} not installed. Run: sudo $0 install"
    exit 1
  fi
}

# ── Install ───────────────────────────────────────────────────────────────
install() {
  require_root

  if [ ! -f "$ENV_FILE" ]; then
    red "Missing $ENV_FILE — create it from .env.sample first."
    exit 1
  fi

  if [ ! -x "${SCRIPT_DIR}/.venv/bin/uvicorn" ]; then
    red "Virtual environment not found. Run: python3 -m venv .venv && .venv/bin/pip install -r requirements.txt"
    exit 1
  fi

  blue "Installing ${SERVICE_NAME} service…"

  # Host e porta non sono cablati: la unit li legge da .env a ogni avvio.
  cat > "$SERVICE_FILE" <<EOF
[Unit]
Description=Lobby — Jellyfin Media Browser
After=network.target

[Service]
Type=simple
User=${RUN_USER}
WorkingDirectory=${SCRIPT_DIR}
Environment=LOBBY_HOST=${DEFAULT_HOST}
Environment=LOBBY_PORT=${DEFAULT_PORT}
EnvironmentFile=${ENV_FILE}
ExecStart=${SCRIPT_DIR}/.venv/bin/uvicorn main:app --host \${LOBBY_HOST} --port \${LOBBY_PORT}
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF

  # Residuo del vecchio lobby.sh standalone
  rm -f "${SCRIPT_DIR}/.lobby.pid"

  systemctl daemon-reload
  systemctl enable "${SERVICE_NAME}"
  systemctl restart "${SERVICE_NAME}"

  green "✓ Lobby installed and started."
  systemctl status --no-pager "${SERVICE_NAME}" || true
}

# ── Uninstall ──────────────────────────────────────────────────────────────
uninstall() {
  require_root
  blue "Removing ${SERVICE_NAME} service…"
  systemctl stop "${SERVICE_NAME}" 2>/dev/null || true
  systemctl disable "${SERVICE_NAME}" 2>/dev/null || true
  rm -f "$SERVICE_FILE"
  rm -f "${SCRIPT_DIR}/.lobby.pid"
  systemctl daemon-reload
  green "✓ Lobby uninstalled."
}

# ── Commands ───────────────────────────────────────────────────────────────
case "${1:-}" in
  install)   install ;;
  uninstall) uninstall ;;
  start)     require_root; require_unit; systemctl start   "${SERVICE_NAME}"; green "✓ started" ;;
  stop)      require_root; require_unit; systemctl stop    "${SERVICE_NAME}"; green "✓ stopped" ;;
  restart)   require_root; require_unit; systemctl restart "${SERVICE_NAME}"; green "✓ restarted" ;;
  enable)    require_root; require_unit; systemctl enable  "${SERVICE_NAME}"; green "✓ enabled" ;;
  disable)   require_root; require_unit; systemctl disable "${SERVICE_NAME}"; green "✓ disabled" ;;
  status)    require_unit; systemctl status --no-pager "${SERVICE_NAME}" ;;
  *)
    echo "Usage: $0 {install|uninstall|start|stop|restart|enable|disable|status}"
    exit 1
    ;;
esac
