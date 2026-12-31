#!/usr/bin/env bash
# Builds the bot's own Python environment. Called by install.sh and
# `hetzner update`; safe to re-run, does nothing when already up to date.
#
# The distro's Python is never used: a pinned uv fetches a pinned CPython into
# .python/, and every package comes from requirements.lock (exact versions,
# hash-checked, prebuilt wheels only). A distro upgrade cannot break the bot.
set -euo pipefail

PYTHON_VERSION="3.13.18"
UV_VERSION="0.14.0"
UV_SHA256_x86_64="5ef099434875a9c9178db4c6d058b829f9b0619aaf9258ee38dec848acc216b9"
UV_SHA256_aarch64="8c02faed8eca1fba99194a9ee56c4795ff78d894bb28559cc2898257d7a88fef"

cd "$(dirname "$(readlink -f "$0")")"

want="$(cat setup-env.sh requirements.lock | sha256sum | cut -d' ' -f1)"
if [ "$(cat venv/.built-from 2>/dev/null)" = "$want" ] && venv/bin/python -c '' 2>/dev/null; then
    exit 0
fi

arch="$(uname -m)"
case "$arch" in
    x86_64)  sha="$UV_SHA256_x86_64" ;;
    aarch64) sha="$UV_SHA256_aarch64" ;;
    *) echo "Unsupported CPU: $arch (x86_64 and aarch64 only)" >&2; exit 1 ;;
esac

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp" venv.new' EXIT

curl -fsSL --retry 3 --connect-timeout 15 -o "$tmp/uv.tar.gz" \
    "https://github.com/astral-sh/uv/releases/download/$UV_VERSION/uv-$arch-unknown-linux-gnu.tar.gz"
echo "$sha  $tmp/uv.tar.gz" | sha256sum -c --quiet -
tar -xzf "$tmp/uv.tar.gz" -C "$tmp" --strip-components=1

export UV_NO_CONFIG=1 UV_CACHE_DIR="$tmp/cache" UV_LINK_MODE=copy
export UV_PYTHON_INSTALL_DIR="$PWD/.python" UV_PYTHON_PREFERENCE=only-managed

# Build beside the live venv and swap at the end, so a failed download
# leaves the working one alone.
rm -rf venv.new
"$tmp/uv" python install --quiet --no-bin "$PYTHON_VERSION"
"$tmp/uv" venv --quiet --relocatable --seed --python "$PYTHON_VERSION" venv.new
"$tmp/uv" pip install --quiet --python venv.new/bin/python \
    --require-hashes --only-binary :all: -r requirements.lock
venv.new/bin/python -c 'import telegram.ext, aiohttp, paramiko, apscheduler, dotenv'
echo "$want" > venv.new/.built-from

rm -rf venv
mv venv.new venv
echo "Python $PYTHON_VERSION ready."
