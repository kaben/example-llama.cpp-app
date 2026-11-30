#!/usr/bin/env bash
# Start llama-server (router mode) in the background with Docker Compose. Settings come from .env.
# Stop it with: docker compose down
set -euo pipefail
cd "$(dirname "$0")"
[ -f .env ] || { echo "No .env: run 'cp .env.example .env' and check its settings." >&2; exit 1; }
set -a   # export every setting in .env
# shellcheck source=.env.example
. ./.env
set +a

# Run as you, so the server can read your model cache and API keys and write the slots directory.
# (bash's own UID is read-only and not exported, so Compose can't use it.)
USER_UID="${USER_UID:-$(id -u)}"
USER_GID="${USER_GID:-$(id -g)}"
export USER_UID USER_GID

if [ ! -s "$API_KEYS" ]; then
    echo "API key file $API_KEYS is missing or empty. Create one with:" >&2
    echo "  mkdir -p \"$(dirname "$API_KEYS")\" && openssl rand -hex 32 > \"$API_KEYS\" && chmod 600 \"$API_KEYS\"" >&2
    exit 1
fi
mkdir -p "$KV_SLOTS"

docker compose up -d
echo "llama-server is starting on http://$BIND (logs: docker compose logs -f llama)"
