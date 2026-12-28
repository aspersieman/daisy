#!/usr/bin/env bash
set -euo pipefail

SERVICE_NAME="${SERVICE_NAME:-daisy}"
REMOTE_DIR="${REMOTE_DIR:-/srv/daisy}"
RUN_USER="${RUN_USER:-daisy}"
SSH_PORT="${SSH_PORT:-22}"
GOARCH="${GOARCH:-amd64}"
TARGET="${1:-${SSH_TARGET:-}}"

if [[ "${TARGET}" == "--help" || "${TARGET}" == "-h" ]]; then
  echo "Usage: $0 [user@host]"
  echo "Environment: SSH_TARGET SSH_PORT REMOTE_DIR SERVICE_NAME RUN_USER GOARCH SKIP_BUILD"
  exit 0
fi
if [[ -z "$TARGET" ]]; then
  read -r -p "SSH target (user@host): " TARGET
fi
[[ -n "$TARGET" ]] || { echo "An SSH target is required." >&2; exit 1; }
[[ "$SERVICE_NAME" =~ ^[A-Za-z0-9_.@-]+$ ]] || { echo "Invalid SERVICE_NAME." >&2; exit 1; }
[[ "$RUN_USER" =~ ^[A-Za-z_][A-Za-z0-9_-]*$ ]] || { echo "Invalid RUN_USER." >&2; exit 1; }
[[ "$REMOTE_DIR" =~ ^/[A-Za-z0-9._/-]+$ && "$REMOTE_DIR" != *..* ]] || {
  echo "REMOTE_DIR must be an absolute path without parent-directory components." >&2
  exit 1
}
for cmd in ssh rsync; do
  command -v "$cmd" >/dev/null || { echo "$cmd is required." >&2; exit 1; }
done

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"
if [[ -z "${SKIP_BUILD:-}" ]]; then
  command -v go >/dev/null || { echo "Go is required." >&2; exit 1; }
  command -v pnpm >/dev/null || { echo "pnpm is required." >&2; exit 1; }
  pnpm install --frozen-lockfile
  pnpm build:frontend
  (cd backend && CGO_ENABLED=0 GOOS=linux GOARCH="$GOARCH" go build -trimpath -ldflags="-s -w" -o daisy .)
fi
[[ -f backend/daisy ]] || { echo "backend/daisy is missing; build it or unset SKIP_BUILD." >&2; exit 1; }

SSH_OPTS=(-p "$SSH_PORT" -o BatchMode=yes)
SSH=(ssh "${SSH_OPTS[@]}" "$TARGET")
RSYNC=(rsync -az -e "ssh ${SSH_OPTS[*]}")
"${SSH[@]}" "sudo -n true" || {
  echo "SSH access and passwordless sudo are required on the deployment host." >&2
  exit 1
}
"${SSH[@]}" "sudo -n id $RUN_USER >/dev/null 2>&1 || sudo -n useradd --system --home-dir $REMOTE_DIR --shell /usr/sbin/nologin $RUN_USER
sudo -n mkdir -p $REMOTE_DIR/pb_data
sudo -n chown -R $RUN_USER:$RUN_USER $REMOTE_DIR"

STAGE="$("${SSH[@]}" mktemp -d)"
cleanup() { "${SSH[@]}" "rm -rf '$STAGE'" >/dev/null 2>&1 || true; }
trap cleanup EXIT
"${RSYNC[@]}" backend/daisy "$TARGET:$STAGE/daisy"
"${SSH[@]}" "sudo -n install -o $RUN_USER -g $RUN_USER -m 755 $STAGE/daisy $REMOTE_DIR/daisy.new
sudo -n mv -f $REMOTE_DIR/daisy.new $REMOTE_DIR/daisy
sudo -n chown -R $RUN_USER:$RUN_USER $REMOTE_DIR
if [ ! -f /etc/systemd/system/$SERVICE_NAME.service ]; then
  printf '[Unit]\\nDescription=Daisy wellness journal\\nAfter=network.target\\n\\n[Service]\\nType=simple\\nUser=$RUN_USER\\nWorkingDirectory=$REMOTE_DIR\\nExecStart=$REMOTE_DIR/daisy serve --http=0.0.0.0:8090\\nRestart=always\\nRestartSec=5s\\n\\n[Install]\\nWantedBy=multi-user.target\\n' | sudo -n tee /etc/systemd/system/$SERVICE_NAME.service >/dev/null
  sudo -n systemctl daemon-reload
  sudo -n systemctl enable $SERVICE_NAME
fi
sudo -n systemctl restart $SERVICE_NAME
sudo -n systemctl --no-pager --full status $SERVICE_NAME"
echo "Daisy deployed to $TARGET:$REMOTE_DIR"
