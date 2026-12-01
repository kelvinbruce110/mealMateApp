#!/usr/bin/env bash
#
# deploy-mealmate.sh
# Rolling deployment of the MealMate Express app to the ALU intranet servers:
#   7356-web-01 (18.132.198.239) and 7356-web-02 (13.135.162.185),
#   behind the HAProxy load balancer 7356-lb-01 (13.40.43.83).
#   HTTPS is terminated at the load balancer:
#     https://mealmate.kelvinbruce.dynv6.net/  (primary)
#     https://13.40.43.83/                     (IP fallback)
#
# What it does
#   1. Builds a clean release archive of ./mealmate
#      (excludes node_modules, .env, tests, .git)
#   2. Installs Node.js 22 on each web server if it is missing (arch-aware)
#   3. Stages the release in /opt/mealmate.new, runs `npm ci --omit=dev`
#      and a syntax check while the old version keeps serving
#   4. Swaps the release, writes .env + systemd unit, restarts and health-checks
#   5. Verifies the node directly and through the load balancer before
#      moving to the next node (rolling, zero-downtime at the LB)
#   6. Keeps /opt/mealmate.prev for automatic rollback on health failure
#   7. Updates nginx with gzip, direct static serving, cache headers and
#      hardening (server_tokens off, body-size cap, dotfile denial)
#
# Usage (from Windows, via WSL)
#   wsl bash deploy-mealmate.sh              # rolling deploy
#   wsl bash deploy-mealmate.sh --check      # health-check only, no changes
#   wsl bash deploy-mealmate.sh --help
#
# Requirements
#   - Run inside WSL (Linux bash with ssh, tar, curl, sha256sum, flock)
#   - Passwordless sudo on the servers (the script uses `sudo -n`)
#   - The SSH private key used by the intranet profile
#
# Overridable environment variables
#   APP_DIR              local app folder        (default: ./mealmate)
#   SSH_KEY              private key path        (default: ~/.ssh/school)
#   SSH_KEY_PASSPHRASE   key passphrase          (default: betty)
#   SSH_USER             remote user             (default: ubuntu)
#   WEB_SERVERS          space-separated IPs     (default: 18.132.198.239 13.135.162.185)
#   LB_IP                load balancer IP        (default: 13.40.43.83)
#   APP_HOST             public HTTPS hostname  (default: mealmate.kelvinbruce.dynv6.net)
#   NODE_VERSION         Node.js release         (default: v22.23.5)
#   MEALMATE_EMAIL       Open Food Facts contact (default: b.mupenzi1@alustudent.com)
#   MEALMATE_TIMEOUT_MS  upstream timeout        (default: 15000)
#   HEALTH_RETRIES       health-check attempts   (default: 20)
#   HEALTH_DELAY         seconds between checks  (default: 1)
#   HEALTH_TIMEOUT       curl timeout in seconds (default: 3)
#   FORCE=1              deploy even if a node is unhealthy
#   SKIP_NGINX=1         deploy the app but leave nginx untouched
#   SKIP_LB_CHECK=1      skip the load-balancer gate between nodes
#
# Safety
#   This script never writes to the local app folder. It creates one temporary
#   directory (archive + decrypted key copy) and deletes it on exit.
#   On each server the previous nginx config is kept as
#   /etc/nginx/sites-available/default.bak-<timestamp>, and the previous
#   release is kept as /opt/mealmate.prev for rollback.
#
set -euo pipefail
umask 077

# ----------------------------------------------------------------- settings
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_DIR="${APP_DIR:-$SCRIPT_DIR/mealmate}"
SSH_KEY="${SSH_KEY:-$HOME/.ssh/school}"
SSH_KEY_PASSPHRASE="${SSH_KEY_PASSPHRASE:-betty}"
SSH_USER="${SSH_USER:-ubuntu}"
LB_IP="${LB_IP:-13.40.43.83}"
APP_HOST="${APP_HOST:-mealmate.kelvinbruce.dynv6.net}"
NODE_VERSION="${NODE_VERSION:-v22.23.5}"
MEALMATE_EMAIL="${MEALMATE_EMAIL:-b.mupenzi1@alustudent.com}"
MEALMATE_TIMEOUT_MS="${MEALMATE_TIMEOUT_MS:-15000}"
SKIP_NGINX="${SKIP_NGINX:-0}"
SKIP_LB_CHECK="${SKIP_LB_CHECK:-0}"
FORCE="${FORCE:-0}"
HEALTH_RETRIES="${HEALTH_RETRIES:-20}"
HEALTH_DELAY="${HEALTH_DELAY:-1}"
HEALTH_TIMEOUT="${HEALTH_TIMEOUT:-3}"

if [ -n "${WEB_SERVERS:-}" ]; then
  read -r -a SERVERS <<< "$WEB_SERVERS"
else
  SERVERS=(18.132.198.239 13.135.162.185)
fi

log()  { printf '==> %s\n' "$*"; }
fail() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

MODE=deploy
case "${1:-}" in
  -h|--help)
    awk 'NR > 1 { if ($0 ~ /^#/) { sub(/^# ?/, ""); print } else { exit } }' "$0"
    exit 0
    ;;
  --check)
    MODE=check
    ;;
  "")
    ;;
  *)
    fail "unknown argument: $1 (use --help)"
    ;;
esac

# --------------------------------------------------------- health-only mode
if [ "$MODE" = "check" ]; then
  command -v curl >/dev/null 2>&1 || fail "required command not found: curl"
  log "checking direct endpoints"
  for ip in "${SERVERS[@]}"; do
    printf '  %-16s ' "$ip"
    curl -fsS -m "$HEALTH_TIMEOUT" "http://$ip/api/health" || fail "health check failed on $ip"
    echo
  done

  log "checking load balancer"
  ok=0
  for _ in $(seq 1 "$HEALTH_RETRIES"); do
    if curl -fsS -m "$HEALTH_TIMEOUT" "http://$LB_IP/api/health" >/dev/null 2>&1; then
      ok=1
      break
    fi
    sleep "$HEALTH_DELAY"
  done
  [ "$ok" -eq 1 ] || fail "load balancer health check failed"

  for i in 1 2 3 4 5 6; do
    printf '  request %s: ' "$i"
    curl -fsS -m "$HEALTH_TIMEOUT" "http://$LB_IP/api/health" || fail "load balancer check failed"
    echo
  done

  log "checking HTTPS at the load balancer"
  if curl -fsS -m "$HEALTH_TIMEOUT" "https://$APP_HOST/api/health" >/dev/null 2>&1; then
    echo "  https://$APP_HOST/ OK"
  elif curl -fsS -m "$HEALTH_TIMEOUT" "https://$LB_IP/api/health" >/dev/null 2>&1; then
    echo "  WARN: https://$APP_HOST/ failed; IP fallback https://$LB_IP/ OK"
  else
    echo "  WARN: HTTPS check failed (HTTP fallback is still available)"
  fi
  exit 0
fi

# ---------------------------------------------------------------- preflight
[ -d "$APP_DIR" ]                  || fail "app folder not found: $APP_DIR"
[ -f "$APP_DIR/package.json" ]     || fail "missing package.json in $APP_DIR"
[ -f "$APP_DIR/package-lock.json" ] || fail "missing package-lock.json in $APP_DIR"
[ -f "$SSH_KEY" ]                  || fail "ssh key not found: $SSH_KEY"
for cmd in ssh tar curl sha256sum ssh-keygen; do
  command -v "$cmd" >/dev/null 2>&1 || fail "required command not found: $cmd"
done
case "$MEALMATE_EMAIL" in
  *"'"*) fail "MEALMATE_EMAIL must not contain a single quote" ;;
esac

# Prevent two deploys from swapping releases at the same time.
if command -v flock >/dev/null 2>&1; then
  exec 9>"${TMPDIR:-/tmp}/mealmate-deploy.lock"
  flock -n 9 || fail "another deployment is already running"
fi

# A rolling deploy is only safe when the cluster is currently healthy.
log "preflight: checking current cluster health"
unhealthy=0
for ip in "${SERVERS[@]}"; do
  if curl -fsS -m "$HEALTH_TIMEOUT" "http://$ip/api/health" >/dev/null 2>&1; then
    echo "  $ip OK"
  else
    echo "  $ip UNHEALTHY"
    unhealthy=1
  fi
done
if [ "$unhealthy" -eq 1 ] && [ "$FORCE" != "1" ]; then
  fail "refusing to deploy while a node is unhealthy; set FORCE=1 to override"
fi
if ! curl -fsS -m "$HEALTH_TIMEOUT" "http://$LB_IP/api/health" >/dev/null 2>&1; then
  echo "  WARN: load balancer health check is not passing right now"
fi

WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/mealmate-deploy.XXXXXX")"
ARCHIVE="$WORK_DIR/mealmate-release.tar.gz"
TMP_KEY="$WORK_DIR/ssh_key"
cleanup() { rm -rf "$WORK_DIR"; }
trap cleanup EXIT

# Unlock the key into the temp dir (never leaves it behind).
install -m 600 "$SSH_KEY" "$TMP_KEY"
if ! ssh-keygen -y -P "" -f "$TMP_KEY" >/dev/null 2>&1; then
  log "unlocking SSH key"
  ssh-keygen -p -P "$SSH_KEY_PASSPHRASE" -N "" -f "$TMP_KEY" >/dev/null \
    || fail "could not unlock $SSH_KEY (wrong SSH_KEY_PASSPHRASE?)"
fi

SSH_OPTS=(
  -i "$TMP_KEY"
  -o "BatchMode=yes"
  -o "IdentitiesOnly=yes"
  -o "StrictHostKeyChecking=no"
  -o "UserKnownHostsFile=/dev/null"
  -o "LogLevel=ERROR"
  -o "ConnectTimeout=15"
  -o "ServerAliveInterval=15"
  -o "ServerAliveCountMax=3"
)

# ------------------------------------------------------------- phase A: build
log "building release archive from $APP_DIR"
tar -czf "$ARCHIVE" \
  -C "$(dirname "$APP_DIR")" \
  --exclude='node_modules' \
  --exclude='.env' \
  --exclude='tests' \
  --exclude='.git' \
  "$(basename "$APP_DIR")"
log "archive $(du -h "$ARCHIVE" | cut -f1), sha256 $(sha256sum "$ARCHIVE" | cut -d' ' -f1)"

# --------------------------------------------------- remote bootstrap script
# Quoted heredocs keep nginx/systemd variables literal on the server.
remote_bootstrap() {
  cat <<'REMOTE'
set -euo pipefail

: "${MM_EMAIL:?missing MM_EMAIL}"
: "${MM_TIMEOUT_MS:?missing MM_TIMEOUT_MS}"
: "${MM_NODE_VERSION:?missing MM_NODE_VERSION}"
: "${MM_SKIP_NGINX:?missing MM_SKIP_NGINX}"
: "${MM_HEALTH_RETRIES:?missing MM_HEALTH_RETRIES}"
: "${MM_HEALTH_DELAY:?missing MM_HEALTH_DELAY}"

APP_ROOT=/opt/mealmate
SERVICE=mealmate
echo "==> host: $(hostname)"

# ---------------------------------------------------------------- Node.js
if [ ! -x /usr/local/bin/node ]; then
  case "$(uname -m)" in
    aarch64|arm64) NODE_ARCH=linux-arm64 ;;
    x86_64|amd64)  NODE_ARCH=linux-x64 ;;
    *) echo "unsupported architecture: $(uname -m)" >&2; exit 1 ;;
  esac
  NODE_DIR="node-${MM_NODE_VERSION}-${NODE_ARCH}"
  echo "==> installing Node ${MM_NODE_VERSION} (${NODE_ARCH})"
  cd /tmp
  curl -fsSLO "https://nodejs.org/dist/${MM_NODE_VERSION}/${NODE_DIR}.tar.xz"
  curl -fsSL "https://nodejs.org/dist/${MM_NODE_VERSION}/SHASUMS256.txt" \
    | grep -F "  ${NODE_DIR}.tar.xz" | sha256sum -c -
  sudo -n mkdir -p /usr/local/lib/nodejs
  sudo -n tar -xJf "${NODE_DIR}.tar.xz" -C /usr/local/lib/nodejs
  sudo -n ln -sfn "/usr/local/lib/nodejs/${NODE_DIR}" /usr/local/lib/nodejs/current
  for b in node npm npx; do
    sudo -n ln -sf "/usr/local/lib/nodejs/current/bin/$b" "/usr/local/bin/$b"
  done
  rm -f "${NODE_DIR}.tar.xz"
else
  echo "==> Node already installed: $(/usr/local/bin/node -v)"
fi
node -v
npm -v

# ------------------------------------------- stage the new release (no downtime)
echo "==> staging release in ${APP_ROOT}.new"
sudo -n rm -rf "${APP_ROOT}.new"
sudo -n mkdir -p "${APP_ROOT}.new"
sudo -n tar -xzf /tmp/mealmate-release.tar.gz -C "${APP_ROOT}.new" --strip-components=1
sudo -n chown -R root:www-data "${APP_ROOT}.new"
sudo -n find "${APP_ROOT}.new" -type d -exec chmod 755 {} \;
sudo -n find "${APP_ROOT}.new" -type f -exec chmod 644 {} \;

echo "==> installing production dependencies"
cd "${APP_ROOT}.new"
sudo -n /usr/local/bin/npm ci --omit=dev

echo "==> syntax check"
sudo -n bash -c 'find /opt/mealmate.new/src -name "*.js" -exec /usr/local/bin/node --check {} \;'

# ------------------------------------------------------------------- .env
sudo -n tee "${APP_ROOT}.new/.env" >/dev/null <<ENVFILE
MEALMATE_HOST=127.0.0.1
MEALMATE_PORT=5000
MEALMATE_CONTACT_EMAIL=${MM_EMAIL}
MEALMATE_CACHE_TTL=600
MEALMATE_SERVER_NAME=$(hostname)
MEALMATE_REQUEST_TIMEOUT_MS=${MM_TIMEOUT_MS}
MEALMATE_MAX_RETRIES=2
MEALMATE_RETRY_BASE_MS=250
MEALMATE_CORS_ORIGINS=
NODE_ENV=production
ENVFILE
sudo -n chown root:www-data "${APP_ROOT}.new/.env"
sudo -n chmod 640 "${APP_ROOT}.new/.env"

# --------------------------------------------------------------- systemd
sudo -n tee "/etc/systemd/system/${SERVICE}.service" >/dev/null <<'UNIT'
[Unit]
Description=MealMate Express app
After=network.target

[Service]
Type=simple
User=www-data
Group=www-data
WorkingDirectory=/opt/mealmate
EnvironmentFile=/opt/mealmate/.env
ExecStart=/usr/local/bin/node src/server.js
Restart=always
RestartSec=3
NoNewPrivileges=true
PrivateTmp=true

[Install]
WantedBy=multi-user.target
UNIT

# ------------------------------------------------------- swap the release
echo "==> switching to the new release"
sudo -n systemctl stop "$SERVICE" 2>/dev/null || true
sudo -n rm -rf "${APP_ROOT}.prev"
if [ -d "$APP_ROOT" ]; then
  sudo -n mv "$APP_ROOT" "${APP_ROOT}.prev"
fi
sudo -n mv "${APP_ROOT}.new" "$APP_ROOT"
sudo -n systemctl daemon-reload
sudo -n systemctl enable "$SERVICE" >/dev/null
sudo -n systemctl start "$SERVICE"

# ------------------------------------------------------- wait for health
ok=0
for _ in $(seq 1 "$MM_HEALTH_RETRIES"); do
  if curl -fsS -m 3 http://127.0.0.1:5000/api/health > /tmp/mealmate-health.json 2>/dev/null; then
    ok=1
    break
  fi
  sleep "$MM_HEALTH_DELAY"
done
if [ "$ok" -ne 1 ]; then
  echo "==> health check FAILED on $(hostname); rolling back"
  sudo -n journalctl -u "$SERVICE" -n 40 --no-pager || true
  sudo -n systemctl stop "$SERVICE" 2>/dev/null || true
  if [ -d "${APP_ROOT}.prev" ]; then
    sudo -n rm -rf "$APP_ROOT"
    sudo -n mv "${APP_ROOT}.prev" "$APP_ROOT"
    sudo -n systemctl start "$SERVICE" || true
  fi
  exit 1
fi
cat /tmp/mealmate-health.json
echo
rm -f /tmp/mealmate-health.json

# ----------------------------------------------------------------- nginx
if [ "${MM_SKIP_NGINX}" = "1" ]; then
  echo "==> SKIP_NGINX=1, leaving nginx untouched"
else
  STAMP=$(date +%Y%m%d-%H%M%S)
  BACKUP="/etc/nginx/sites-available/default.bak-$STAMP"
  sudo -n cp /etc/nginx/sites-available/default "$BACKUP"
  echo "==> nginx backup: $BACKUP"
  cat > /tmp/mealmate-nginx.conf <<'NGINX'
server {
    listen 80 default_server;
    listen [::]:80 default_server;
    server_name _;

    root /var/www/html;
    index index.html index.htm index.nginx-debian.html;

    # Security and compression.
    server_tokens off;
    client_max_body_size 16k;
    gzip on;
    gzip_vary on;
    gzip_min_length 1024;
    gzip_comp_level 5;
    gzip_types text/plain text/css text/javascript application/javascript application/json application/xml image/svg+xml;

    add_header X-Served-By $hostname always;

    error_page 404 /404.html;

    location /redirect_me {
        return 301 https://www.youtube.com/watch?v=QH2-TGUlwu4;
    }

    # Serve static assets straight from disk: Node handles API/HTML only.
    location /static/ {
        alias /opt/mealmate/public/static/;
        expires 1h;
        add_header X-Content-Type-Options nosniff always;
        access_log off;
    }

    # Never expose dotfiles.
    location ~ /\. {
        deny all;
    }

    location /api/ {
        proxy_pass http://127.0.0.1:5000;
        proxy_http_version 1.1;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_set_header Connection "";
        proxy_read_timeout 60s;
        proxy_connect_timeout 10s;
    }

    location / {
        proxy_pass http://127.0.0.1:5000;
        proxy_http_version 1.1;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_set_header Connection "";
        proxy_read_timeout 60s;
        proxy_connect_timeout 10s;
        proxy_intercept_errors on;
    }
}
NGINX
  sudo -n cp /tmp/mealmate-nginx.conf /etc/nginx/sites-available/default
  sudo -n chmod 644 /etc/nginx/sites-available/default
  rm -f /tmp/mealmate-nginx.conf

  if sudo -n nginx -t; then
    if sudo -n systemctl reload nginx; then
      echo "==> nginx reloaded"
    else
      echo "==> nginx reload failed, restoring $BACKUP"
      sudo -n cp "$BACKUP" /etc/nginx/sites-available/default
      sudo -n nginx -t && sudo -n systemctl reload nginx || true
      exit 1
    fi
  else
    echo "==> nginx config invalid, restoring $BACKUP"
    sudo -n cp "$BACKUP" /etc/nginx/sites-available/default
    sudo -n nginx -t
    exit 1
  fi
fi

rm -f /tmp/mealmate-release.tar.gz
echo "==> done on $(hostname)"
REMOTE
}

# ---------------------------------------------------- rolling deploy + checks
for ip in "${SERVERS[@]}"; do
  log "deploying to $ip"
  ssh "${SSH_OPTS[@]}" "$SSH_USER@$ip" 'cat > /tmp/mealmate-release.tar.gz' < "$ARCHIVE"
  # shellcheck disable=SC2029  # client-side expansion is intentional here
  ssh "${SSH_OPTS[@]}" "$SSH_USER@$ip" \
    "MM_EMAIL='$MEALMATE_EMAIL' MM_TIMEOUT_MS='$MEALMATE_TIMEOUT_MS' MM_NODE_VERSION='$NODE_VERSION' MM_SKIP_NGINX='$SKIP_NGINX' MM_HEALTH_RETRIES='$HEALTH_RETRIES' MM_HEALTH_DELAY='$HEALTH_DELAY' bash -s" \
    < <(remote_bootstrap)

  log "verifying $ip after deploy"
  ok=0
  for _ in $(seq 1 "$HEALTH_RETRIES"); do
    if curl -fsS -m "$HEALTH_TIMEOUT" "http://$ip/api/health" >/dev/null 2>&1; then
      ok=1
      break
    fi
    sleep "$HEALTH_DELAY"
  done
  [ "$ok" -eq 1 ] || fail "health check failed on $ip after deploy"
  echo "  $ip OK"

  if [ "$SKIP_LB_CHECK" != "1" ]; then
    log "verifying load balancer after $ip"
    ok=0
    for _ in $(seq 1 "$HEALTH_RETRIES"); do
      if curl -fsS -m "$HEALTH_TIMEOUT" "http://$LB_IP/api/health" >/dev/null 2>&1; then
        ok=1
        break
      fi
      sleep "$HEALTH_DELAY"
    done
    [ "$ok" -eq 1 ] || fail "load balancer check failed after deploying $ip"
    echo "  load balancer OK"
  fi
done

log "verifying direct endpoints"
for ip in "${SERVERS[@]}"; do
  printf '  %-16s ' "$ip"
  curl -fsS -m 10 "http://$ip/api/health" || fail "health check failed on $ip"
  echo
done

log "verifying load balancer round-robin"
for i in 1 2 3 4 5 6; do
  printf '  request %s: ' "$i"
  curl -fsS -m 10 "http://$LB_IP/api/health" || fail "load balancer check failed"
  echo
done

log "page title through the load balancer"
curl -fsS -m 10 "http://$LB_IP/" | grep -o '<title>[^<]*</title>' | head -1 || true

log "verifying HTTPS at the load balancer"
if curl -fsS -m 10 "https://$APP_HOST/api/health" >/dev/null 2>&1; then
  echo "  https://$APP_HOST/ OK"
elif curl -fsS -m 10 "https://$LB_IP/api/health" >/dev/null 2>&1; then
  echo "  WARN: https://$APP_HOST/ failed; IP fallback https://$LB_IP/ OK"
else
  echo "  WARN: HTTPS check failed (HTTP fallback is still available)"
fi

cat <<EOF

Deployment complete.

  App (HTTPS):    https://$APP_HOST/
  App (IP):       https://$LB_IP/ (fallback)
  App (HTTP):     http://$LB_IP/ (fallback)
  Direct:         http://${SERVERS[0]}/  http://${SERVERS[1]:-}/
  TLS:            Let's Encrypt certificates (90-day hostname + short-lived IP), auto-renewed on 7356-lb-01
  Service:        mealmate.service (enabled at boot, Restart=always)
  App folder:     /opt/mealmate
  Previous:       /opt/mealmate.prev (automatic rollback on health failure)
  nginx backups:  /etc/nginx/sites-available/default.bak-<timestamp>

Health check only:
  bash deploy-mealmate.sh --check

Rollback (per server):
  sudo systemctl stop mealmate
  sudo rm -rf /opt/mealmate
  sudo mv /opt/mealmate.prev /opt/mealmate
  sudo systemctl start mealmate

EOF
