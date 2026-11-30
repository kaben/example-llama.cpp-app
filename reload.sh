#!/usr/bin/env bash
# Restart llama-server so it reads the model presets file (models.ini) again.
# Loaded models are unloaded; each loads again on its next request.
set -euo pipefail
cd "$(dirname "$0")"
docker compose restart llama
echo "Restarted llama-server (logs: docker compose logs -f llama)"
