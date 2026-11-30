#!/usr/bin/env bash
# Build the llama-server image from llama.cpp. Settings come from .env (see .env.example).
#   LLAMA_SRC set:   build a local checkout's tracked files as they are (uncommitted edits included).
#                    The checkout is only read.
#   LLAMA_SRC empty: clone LLAMA_REF from https://github.com/ggml-org/llama.cpp into a temporary directory.
# Tags: llama-app/llama-server:<commit>[-dirty] and llama-app/llama-server:latest (used by compose.yaml).
set -euo pipefail
cd "$(dirname "$0")"
[ -f .env ] || { echo "No .env: run 'cp .env.example .env' and check its settings." >&2; exit 1; }
set -a   # export every setting in .env
# shellcheck source=.env.example
. ./.env
set +a

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

if [ -n "${LLAMA_SRC:-}" ]; then
    src="$LLAMA_SRC"
else
    src="$tmp/llama.cpp"
    # blob:none: full history and tags (for the web UI version below), file contents only for LLAMA_REF.
    git clone --filter=blob:none --branch "${LLAMA_REF:-master}" https://github.com/ggml-org/llama.cpp "$src"
fi

commit="$(git -C "$src" --no-optional-locks rev-parse --short HEAD)"
if [ -n "$(git -C "$src" --no-optional-locks status --porcelain --untracked-files=no)" ]; then
    commit="${commit}-dirty"
fi
# Web UI version: the checkout's latest release tag (e.g. b12345), so the UI matches the server.
# describe --long gives <tag>-<commits since the tag>-g<sha>, e.g. b12345-12-g2a4daf0e0.
desc="$(git -C "$src" --no-optional-locks describe --tags --long --match 'b[0-9]*' 2>/dev/null || true)"
ui_version="${desc%-*-*}"
ahead="${desc%-*}"; ahead="${ahead##*-}"
if [ -z "$desc" ]; then
    echo "Web UI version: none found (no b* release tags in $src); the build downloads the latest UI."
else
    echo "Web UI version: $ui_version (HEAD is $ahead commits past it)"
fi
# A local checkout updated with `git pull` may lack recent tags, which would pin an old UI.
if [ -n "${LLAMA_SRC:-}" ] && { [ -z "$desc" ] || [ "$ahead" -gt 100 ]; }; then
    echo "Warning: the checkout's release tags look stale, so the web UI may not match the server." >&2
    echo "  Fetch them (the remote that points to ggml-org/llama.cpp), then run build.sh again:" >&2
    echo "  git -C \"$src\" fetch upstream --tags" >&2
fi

# Build context: tracked files as they are in the working tree (no .git, build dirs or venvs).
ctx="$tmp/context"
mkdir "$ctx"
git -C "$src" --no-optional-locks ls-files -z | tar -C "$src" --null -T - -cf - | tar -C "$ctx" -xf -

image=llama-app/llama-server
docker build -f "$PWD/Dockerfile" \
    --build-arg CUDA_VERSION="${CUDA_VERSION:-12.8.1}" \
    --build-arg CUDA_ARCHITECTURES="${CUDA_ARCHITECTURES-70}" \
    --build-arg HF_UI_VERSION="$ui_version" \
    --build-arg LLAMA_COMMIT="$commit" \
    -t "$image:$commit" -t "$image:latest" "$ctx"
echo "Built $image:$commit (also $image:latest): CUDA ${CUDA_VERSION:-12.8.1}, architectures '${CUDA_ARCHITECTURES-70}'"
