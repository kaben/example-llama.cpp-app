#!/usr/bin/env bash
# Start llama-server (router mode) in the background with Docker Compose. Settings come from .env.
# Stop it with: docker compose down

# Shell options:
# `-e`: exit immediately, with its status, when any command fails.
# `-u`: fail on any reference to an unset variable (except `$*` and `$@`).
# `-o pipefail`: a pipeline fails if any command in it fails, not only the last one.
set -euo pipefail
# Switch to directory containing this script.
cd "$(dirname "$0")"
# Exit with error if `.env` not found. Otherwise load `.env`.
[ -f .env ] || { echo "No .env: run 'cp .env.example .env' and check its settings." >&2; exit 1; }
set -a   # export every setting in .env
# shellcheck source=.env.example
. ./.env
set +a

# Run Llama.cpp container as you, so the server can read your model cache and
# API keys and write the slots directory. (bash's own UID is read-only and not
# exported, so Compose can't use it.)
USER_UID="${USER_UID:-$(id -u)}"
USER_GID="${USER_GID:-$(id -g)}"
export USER_UID USER_GID

# Exit with an error if a run setting is missing or empty in .env.
missing=""
for setting in HF_CACHE MODELS_PRESET KV_SLOTS API_KEYS BIND; do
    [ -n "${!setting:-}" ] || missing="$missing $setting"
done
if [ -n "$missing" ]; then
    echo "Missing in .env:$missing (see .env.example for defaults)." >&2
    exit 1
fi

# Exit with an error if the API key file is missing or empty.
if [ ! -s "$API_KEYS" ]; then
    echo "API key file $API_KEYS is missing or empty. Create one with:" >&2
    echo "  mkdir -p \"$(dirname "$API_KEYS")\" && openssl rand -hex 32 > \"$API_KEYS\" && chmod 600 \"$API_KEYS\"" >&2
    exit 1
fi
# Make directory to hold persistent KV-cache slots.
mkdir -p "$KV_SLOTS"

# Launch app.
docker compose up -d
echo "llama-server is starting on http://$BIND (logs: docker compose logs -f llama)"
