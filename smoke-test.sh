#!/usr/bin/env bash
# Smoke test of a built image: starts it on its own (not the compose service) with a throwaway API key
# and runs the README's curl checks, then stops and removes the test container. Settings come from .env
# (HF_CACHE, MODELS_PRESET); these environment variables override the defaults:
#   SMOKE_IMAGE  image to test               (default llama-app/llama-server:latest)
#   SMOKE_MODEL  a model already in HF_CACHE (default ggml-org/Qwen3.5-0.8B-GGUF:Q8_0, see README)
#   SMOKE_PORT   host port                   (default 9931; must be free: stop the service first)
#   SMOKE_GPUS   value for docker run --gpus (default all; e.g. device=0 for one GPU)
# Checks: requests without a key and with a wrong key are rejected (401); /v1/models lists the model;
# a chat completion returns text. Exit status 0 when every check passed.

# `-e`: exit on any failing command; `-u`: fail on unset variables; `-o pipefail`: a pipeline fails if
# any command in it fails.
set -euo pipefail
cd "$(dirname "$0")"
[ -f .env ] || { echo "No .env: run 'cp .env.example .env' and check its settings." >&2; exit 1; }
set -a   # export every setting in .env
# shellcheck source=.env.example
. ./.env
set +a

image=${SMOKE_IMAGE:-llama-app/llama-server:latest}
model=${SMOKE_MODEL:-ggml-org/Qwen3.5-0.8B-GGUF:Q8_0}
port=${SMOKE_PORT:-9931}
gpus=${SMOKE_GPUS:-all}
name=llama-app-smoke-test
base=http://127.0.0.1:$port

# Scratch directory for the throwaway key; remove it and the container on any exit.
tmp="$(mktemp -d)"
trap 'docker rm -f "$name" >/dev/null 2>&1 || true; rm -rf "$tmp"' EXIT
key="$(openssl rand -hex 32)"
echo "$key" > "$tmp/api-keys"

# The port must be free (a running service would answer instead of the image under test).
if (exec 3<>"/dev/tcp/127.0.0.1/$port") 2>/dev/null; then
    echo "Port $port is in use. Stop the service first (docker compose down) or set SMOKE_PORT." >&2
    exit 1
fi

echo "Image $image ($(docker run --rm --entrypoint cat "$image" /etc/llama-commit 2>/dev/null || echo '?')), model $model"
docker rm -f "$name" >/dev/null 2>&1 || true
# Same server options as compose.yaml, minus the slots directory.
docker run -d --name "$name" --gpus "$gpus" --user "$(id -u):$(id -g)" \
    -p "127.0.0.1:$port:9931" -e HF_HUB_CACHE=/hf \
    -v "$HF_CACHE:/hf:ro" -v "$(realpath "$MODELS_PRESET"):/config/models.ini:ro" \
    -v "$tmp/api-keys:/run/secrets/api_keys:ro" \
    "$image" --host 0.0.0.0 --port 9931 --models-preset /config/models.ini \
    --api-key-file /run/secrets/api_keys >/dev/null

# Wait up to 2 minutes for the server to answer /health.
for _ in $(seq 60); do
    curl -fsS -m 5 "$base/health" >/dev/null 2>&1 && break
    [ "$(docker inspect -f '{{.State.Running}}' "$name" 2>/dev/null)" = true ] || break
    sleep 2
done
if ! curl -fsS -m 5 "$base/health" >/dev/null 2>&1; then
    echo "FAIL: server did not come up. Last log lines:"; docker logs --tail 40 "$name" 2>&1; exit 1
fi

failed=0
check() {  # check NAME OK(0|1) DETAIL
    if [ "$2" = 1 ]; then echo "PASS: $1"; else echo "FAIL: $1: $3"; failed=1; fi
}
code() { curl -s -m 30 -o /dev/null -w '%{http_code}' "$@"; }

c=$(code "$base/v1/models")
check "request without a key is rejected" "$([ "$c" = 401 ] && echo 1 || echo 0)" "HTTP $c, want 401"
c=$(code "$base/v1/models" -H "Authorization: Bearer wrong-$key")
check "request with a wrong key is rejected" "$([ "$c" = 401 ] && echo 1 || echo 0)" "HTTP $c, want 401"

models=$(curl -s -m 30 "$base/v1/models" -H "Authorization: Bearer $key")
check "/v1/models lists $model" "$(grep -qF "\"$model\"" <<<"$models" && echo 1 || echo 0)" "$(head -c 300 <<<"$models")"

# The first request for a model loads it, which can take a while.
reply=$(curl -s -m 300 "$base/v1/chat/completions" -H "Authorization: Bearer $key" \
    -H 'Content-Type: application/json' \
    -d "{\"model\": \"$model\", \"max_tokens\": 64, \"messages\": [{\"role\": \"user\", \"content\": \"Say hello.\"}]}")
text=$(python3 -I -c 'import json,sys
try: m=json.load(sys.stdin)["choices"][0]["message"]; print((m.get("content") or m.get("reasoning_content") or "").strip()[:200])
except Exception: pass' <<<"$reply")
check "chat completion returns text" "$([ -n "$text" ] && echo 1 || echo 0)" "$(head -c 300 <<<"$reply")"
[ -n "$text" ] && echo "  reply: ${text//$'\n'/ }"

if [ "$failed" = 0 ]; then echo "Smoke test passed."; else
    echo "Smoke test FAILED. Last log lines:"; docker logs --tail 40 "$name" 2>&1; fi
exit "$failed"
