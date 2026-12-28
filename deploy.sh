#!/usr/bin/env bash
#
# Deploy Pocketvue to a Linux server over SSH and run it under systemd.
# Follows the "Deploying the Binary" section of README.md.
#
# Usage: ./deploy.sh [user@host] [--reconfigure]
#
#   - First deployment: uploads binary + pb_data/, prompts for configuration,
#     creates the systemd unit, enables and starts it.
#   - Later deployments: uploads the new binary (atomic swap) and restarts the
#     service. Existing server data in pb_data/ is NEVER overwritten.
#   - --reconfigure: re-prompt and rewrite the systemd unit.
#
# Env overrides: SSH_PORT, REMOTE_DIR, SERVICE_NAME, GOARCH, SKIP_BUILD=1

set -euo pipefail

SERVICE_NAME="${SERVICE_NAME:-daisy}"
REMOTE_DIR="${REMOTE_DIR:-/srv/daisy}"
SSH_PORT="${SSH_PORT:-22}"
GOARCH="${GOARCH:-amd64}"
RUN_USER="${RUN_USER:-daisy}"

GREEN='\033[0;32m'; YELLOW='\033[1;33m'; RED='\033[0;31m'; NC='\033[0m'
info() { echo -e "${GREEN}==>${NC} $*"; }
warn() { echo -e "${YELLOW}==>${NC} $*"; }
die()  { echo -e "${RED}error:${NC} $*" >&2; exit 1; }

cd "$(dirname "${BASH_SOURCE[0]}")"

TARGET=""; RECONFIGURE=0
for arg in "$@"; do
  case "$arg" in
    --reconfigure) RECONFIGURE=1 ;;
    -h|--help) sed -n '2,15p' "$0"; exit 0 ;;
    *) TARGET="$arg" ;;
  esac
done

prompt() { # prompt <var> <label> <default> [secret]
  local var=$1 label=$2 default=${3:-} secret=${4:-} value
  if [[ -n "$secret" ]]; then
    read -r -s -p "$label: " value; echo
  else
    read -r -p "$label${default:+ [$default]}: " value
  fi
  printf -v "$var" '%s' "${value:-$default}"
}

for cmd in ssh rsync; do command -v "$cmd" >/dev/null || die "$cmd is required"; done
if [[ -z "${SKIP_BUILD:-}" ]]; then
  for cmd in pnpm go; do command -v "$cmd" >/dev/null || die "$cmd is required"; done
fi

[[ -n "$TARGET" ]] || prompt TARGET "SSH target (user@host)" ""
[[ -n "$TARGET" ]] || die "SSH target is required"

SSH_OPTS=(-p "$SSH_PORT" -o ControlMaster=auto -o ControlPersist=60 -o "ControlPath=/tmp/pocketvue-deploy-%C")
SSH=(ssh "${SSH_OPTS[@]}" "$TARGET")
trap 'ssh "${SSH_OPTS[@]}" -O exit "$TARGET" 2>/dev/null || true' EXIT

# Run a command string as root on the server. Non-root users are prompted once
# for their sudo password (unless sudo is passwordless); it is fed to `sudo -S`
# over stdin so no remote TTY is needed.
SUDO_PW=""; USE_SUDO=0
shq() { printf "'%s'" "${1//\'/\'\\\'\'}"; }
rsudo() {
  if [[ $USE_SUDO -eq 0 ]]; then "${SSH[@]}" "$1"
  else printf '%s\n' "$SUDO_PW" | "${SSH[@]}" "sudo -S -p '' sh -c $(shq "$1")"; fi
}
if [[ "$("${SSH[@]}" id -u)" != "0" ]]; then
  USE_SUDO=1
  if ! "${SSH[@]}" "sudo -n true" 2>/dev/null; then
    read -r -s -p "[sudo] password for ${TARGET%%@*} on ${TARGET#*@}: " SUDO_PW; echo
    rsudo "true" 2>/dev/null || die "sudo authentication failed"
  fi
fi

UNIT="/etc/systemd/system/${SERVICE_NAME}.service"
if rsudo "test -f $UNIT"; then EXISTS=1; else EXISTS=0; fi

# ---- 1. Build -------------------------------------------------------------
if [[ -z "${SKIP_BUILD:-}" ]]; then
  info "Building for production (linux/$GOARCH)"
  pnpm install --frozen-lockfile
  (cd frontend && pnpm install --frozen-lockfile)
  pnpm run build:frontend
  (cd backend && CGO_ENABLED=0 GOOS=linux GOARCH="$GOARCH" \
    go build -ldflags="-s -w" -o pocketvue .)
fi
BINARY="backend/pocketvue"
[[ -f "$BINARY" ]] || die "$BINARY not found"

# ---- Configuration (only when creating/reconfiguring the unit) ------------
if [[ $EXISTS -eq 0 || $RECONFIGURE -eq 1 ]]; then
  info "Configuring service"
  DOMAIN=""
  while [[ -z "$DOMAIN" ]]; do prompt DOMAIN "Domain served (e.g. example.com)" ""; done
  DOMAIN="${DOMAIN#http://}"; DOMAIN="${DOMAIN#https://}"; DOMAIN="${DOMAIN%%/*}"
  [[ "$DOMAIN" =~ ^[A-Za-z0-9.-]+$ ]] || die "invalid domain: $DOMAIN"
  prompt FRONTEND_URL "FRONTEND_URL (required)" "https://$DOMAIN"
  [[ -n "$FRONTEND_URL" ]] || die "FRONTEND_URL is required"
  prompt POLAR_ENVIRONMENT "POLAR_ENVIRONMENT (optional: production/sandbox)" ""
  prompt POLAR_ACCESS_TOKEN "POLAR_ACCESS_TOKEN (optional)" "" secret
  prompt POLAR_WEBHOOK_SECRET "POLAR_WEBHOOK_SECRET (optional)" "" secret

  env_line() { # systemd-safe Environment= line; skip empty values
    [[ -n "$2" ]] || return 0
    [[ "$2" != *$'\n'* && "$2" != *\"* && "$2" != *\\* && "$2" != *%* ]] \
      || die "$1 contains unsupported characters (newline, quote, backslash or %)"
    echo "Environment=\"$1=$2\""
  }

  UNIT_FILE="$(mktemp)"
  chmod 600 "$UNIT_FILE"
  trap 'rm -f "$UNIT_FILE"; ssh "${SSH_OPTS[@]}" -O exit "$TARGET" 2>/dev/null || true' EXIT
  {
    cat <<UNIT
[Unit]
Description=pocketvue
After=network.target

[Service]
Type=simple
User=$RUN_USER
WorkingDirectory=$REMOTE_DIR
ExecStart=$REMOTE_DIR/pocketvue serve $DOMAIN
Restart=always
RestartSec=5s
AmbientCapabilities=CAP_NET_BIND_SERVICE
StandardOutput=append:$REMOTE_DIR/errors.log
StandardError=append:$REMOTE_DIR/errors.log
UNIT
    env_line FRONTEND_URL "$FRONTEND_URL"
    env_line POLAR_ENVIRONMENT "$POLAR_ENVIRONMENT"
    env_line POLAR_ACCESS_TOKEN "$POLAR_ACCESS_TOKEN"
    env_line POLAR_WEBHOOK_SECRET "$POLAR_WEBHOOK_SECRET"
    printf '\n[Install]\nWantedBy=multi-user.target\n'
  } > "$UNIT_FILE"
fi

# ---- 2. Copy binary and pb_data -------------------------------------------
info "Preparing $REMOTE_DIR on server"
rsudo "id $RUN_USER >/dev/null 2>&1 || useradd --system --home-dir $REMOTE_DIR --shell /usr/sbin/nologin $RUN_USER
mkdir -p $REMOTE_DIR && chown $RUN_USER: $REMOTE_DIR"

# Stage uploads in a temp dir the SSH user can write to, then move into place.
STAGE="$("${SSH[@]}" mktemp -d)"
trap '${SSH[@]} rm -rf "$STAGE" 2>/dev/null || true; rm -f "${UNIT_FILE:-}"; ssh "${SSH_OPTS[@]}" -O exit "$TARGET" 2>/dev/null || true' EXIT

info "Uploading binary"
rsync -az -e "ssh ${SSH_OPTS[*]}" "$BINARY" "$TARGET:$STAGE/pocketvue"

HAS_DATA=0
if rsudo "test -d $REMOTE_DIR/pb_data"; then HAS_DATA=1; fi
if [[ $HAS_DATA -eq 0 && -d backend/pb_data ]]; then
  info "First deployment: uploading pb_data/"
  rsync -az -e "ssh ${SSH_OPTS[*]}" backend/pb_data/ "$TARGET:$STAGE/pb_data/"
  rsudo "mv $STAGE/pb_data $REMOTE_DIR/pb_data"
elif [[ $HAS_DATA -eq 1 ]]; then
  warn "pb_data/ already exists on server; leaving it untouched"
fi

# Atomic binary swap: running process keeps the old inode until restart.
rsudo "install -o $RUN_USER -g $RUN_USER -m 755 $STAGE/pocketvue $REMOTE_DIR/pocketvue.new \
  && mv -f $REMOTE_DIR/pocketvue.new $REMOTE_DIR/pocketvue \
  && chown -R $RUN_USER: $REMOTE_DIR"

# ---- 3-5. systemd -----------------------------------------------------------
if [[ $EXISTS -eq 0 || $RECONFIGURE -eq 1 ]]; then
  info "Installing systemd unit $UNIT"
  rsync -a -e "ssh ${SSH_OPTS[*]}" "$UNIT_FILE" "$TARGET:$STAGE/unit"
  rsudo "install -m 644 -o root -g root $STAGE/unit $UNIT && systemctl daemon-reload"
fi

if [[ $EXISTS -eq 1 ]]; then
  info "Restarting $SERVICE_NAME"
  rsudo "systemctl restart $SERVICE_NAME"
else
  info "Enabling and starting $SERVICE_NAME"
  rsudo "systemctl enable $SERVICE_NAME && systemctl start $SERVICE_NAME"
fi

sleep 2
if rsudo "systemctl is-active --quiet $SERVICE_NAME"; then
  info "Deployed. $SERVICE_NAME is running."
  if [[ $EXISTS -eq 0 ]]; then
    read -r -p "Create/update a PocketBase super-admin now? [Y/n]: " ANS
    if [[ ! "${ANS:-Y}" =~ ^[Nn] ]]; then
      read -r -p "Super-admin email: " SU_EMAIL
      read -r -s -p "Super-admin password (min 10 chars): " SU_PASS; echo
      if [[ -n "$SU_EMAIL" && ${#SU_PASS} -ge 10 ]]; then
        rsudo "cd $REMOTE_DIR && runuser -u $RUN_USER -- ./pocketvue superuser upsert $(shq "$SU_EMAIL") $(shq "$SU_PASS") --dir $REMOTE_DIR/pb_data" \
          && info "Super-admin ready: log in at https://${DOMAIN}/_/" \
          || warn "Could not create super-admin"
      else
        warn "Skipped: email required and password must be at least 10 characters"
      fi
    fi
    warn "Then set the Application URL under _ > Settings > Application."
  fi
else
  rsudo "journalctl -u $SERVICE_NAME -n 30 --no-pager" || true
  die "$SERVICE_NAME failed to start"
fi
