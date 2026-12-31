#!/usr/bin/env bash
# Hetzner Server Manager Bot — installer
# Run as root from the repo directory:  bash install.sh
# Installs system tools, the bot's own Python, the systemd service and
# the `hetzner` management CLI. Safe to re-run (idempotent).
set -euo pipefail

SERVICE="hetzner-bot"
DIR="$(cd "$(dirname "$0")" && pwd)"

RED='\033[0;31m'; GREEN='\033[0;32m'; CYAN='\033[0;36m'; PLAIN='\033[0m'
step() { echo -e "${CYAN}==>${PLAIN} $1"; }
fail() { echo -e "${RED}✗ $1${PLAIN}" >&2; exit 1; }

[ "$(id -u)" -eq 0 ] || fail "Run as root: sudo bash install.sh"
command -v apt-get >/dev/null 2>&1 || fail "This installer supports Debian/Ubuntu (apt) only."
[ -f "$DIR/main.py" ] || fail "Run install.sh from inside the repo directory."
cd "$DIR"

step "Installing system tools (git, curl, nano, tzdata)..."
apt-get update -qq
DEBIAN_FRONTEND=noninteractive apt-get install -y -qq git curl ca-certificates tar gzip nano tzdata >/dev/null

step "Setting up the bot's own Python (independent of the system one)..."
bash setup-env.sh || fail "Could not set up Python. Check the connection to github.com and pypi.org, then run this again."

ENV_CREATED=0
if [ ! -f .env ]; then
    cp .env.example .env
    chmod 600 .env
    ENV_CREATED=1
fi

step "Installing the systemd service ($SERVICE)..."
sed "s|__DIR__|$DIR|g" hetzner-bot.service > "/etc/systemd/system/$SERVICE.service"
systemctl daemon-reload
systemctl enable "$SERVICE" >/dev/null 2>&1

step "Installing the 'hetzner' management command..."
install -m 755 hetzner-bot.sh /usr/local/bin/hetzner
rm -f /usr/local/bin/hetzner-bot

echo
echo -e "${GREEN}✅ Installation complete.${PLAIN}"
echo
if [ "$ENV_CREATED" = "1" ]; then
    echo -e "  1) Fill in your tokens:  ${CYAN}nano $DIR/.env${PLAIN}"
    echo -e "  2) Start the bot:        ${CYAN}hetzner start${PLAIN}"
elif systemctl is-active --quiet "$SERVICE"; then
    systemctl restart "$SERVICE"
    echo -e "  The running bot was restarted on the new version."
else
    echo -e "  Start the bot:           ${CYAN}hetzner start${PLAIN}"
fi
echo
echo -e "  Manage anytime:          ${CYAN}hetzner${PLAIN} (menu) — or: hetzner update|status|logs|tz"
