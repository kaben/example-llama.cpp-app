# example-llama.cpp-app

Last verified with llama.cpp [v1.1.1](https://github.com/ggml-org/llama.cpp/releases/tag/v1.1.1) on 2026-12-08: built with CUDA_ARCHITECTURES=86 and passed `smoke-test.sh` (RTX 3090).

Run [llama.cpp](https://github.com/ggml-org/llama.cpp)'s `llama-server` on an NVIDIA GPU with Docker Compose, in **router mode**. One server lists every model in your Hugging Face cache, loads a model when a request names it, and unloads models to make room. It speaks the OpenAI and Anthropic APIs and has a web UI (see [About llama-server](#about-llama-server)). Per-model settings live in a small presets file, `models.ini`.

The defaults are set for an NVIDIA V100. Other GPUs need one setting changed (see [GPU architectures](#gpu-architectures)).

## Requirements

- An NVIDIA GPU. `.env.example` is configured for a V100 (`CUDA_ARCHITECTURES=70`); for other GPUs, change `CUDA_ARCHITECTURES` (see [GPU architectures](#gpu-architectures)).
- Linux with an NVIDIA driver that supports CUDA 12.x (see [Driver and CUDA compatibility](#driver-and-cuda-compatibility)).
- [Docker](https://docs.docker.com/engine/install/) with the Compose plugin (`docker compose version`).
- The [NVIDIA Container Toolkit](https://docs.nvidia.com/datacenter/cloud-native/container-toolkit/latest/install-guide.html). Check it with:
  ```bash
  docker run --rm --gpus all nvidia/cuda:12.8.1-base-ubuntu24.04 nvidia-smi
  ```
- `git`, and the Hugging Face CLI `hf` for downloading models: `pip install -U huggingface_hub` (or `uv tool install huggingface_hub`).
- An API key file (see [API key](#api-key)); `openssl` to generate a key.

## About llama-server

`llama-server` is llama.cpp's HTTP server. Its documentation: [tools/server/README.md](https://github.com/ggml-org/llama.cpp/blob/master/tools/server/README.md), including
- [OpenAI-compatible API endpoints](https://github.com/ggml-org/llama.cpp/blob/master/tools/server/README.md#openai-compatible-api-endpoints) (`/v1/chat/completions`, `/v1/models`, ...): base URL `http://127.0.0.1:9931/v1`.
- [Anthropic-compatible API endpoints](https://github.com/ggml-org/llama.cpp/blob/master/tools/server/README.md#anthropic-compatible-api-endpoints) (`/v1/messages`): base URL `http://127.0.0.1:9931`.
- [Using multiple models](https://github.com/ggml-org/llama.cpp/blob/master/tools/server/README.md#using-multiple-models): router mode and the presets file.

`llama-server` provides a web interface at the root URL `/` (e.g. `http://127.0.0.1:9931/`).

## Quick start

```bash
git clone https://github.com/kaben/example-llama.cpp-app.git
cd example-llama.cpp-app
cp .env.example .env            # then check the settings in .env
API_KEYS=~/.config/llama.cpp/api-keys   # create an API key (see "API key")
mkdir -p "$(dirname "$API_KEYS")" && openssl rand -hex 32 > "$API_KEYS" && chmod 600 "$API_KEYS"
./build.sh                      # build the image (10-30 minutes)
hf download ggml-org/Qwen3.5-0.8B-GGUF --include 'Qwen3.5-0.8B-Q8_0.gguf'
./launch.sh                     # start the server
```

Then open `http://127.0.0.1:9931/` in a browser (it asks for the API key), or see [Test it with curl](#test-it-with-curl).

## Configuration: `.env`

All settings are in one file, `.env`, in this directory. `build.sh`, `launch.sh` and Docker Compose read it. It isn't in git, so your changes stay local.

`.env.example` is a ready-to-use example: copy it to `.env` (`cp .env.example .env`). Its values work on a typical single-user Linux server with a V100, and its comments show alternative values. Edit `.env`, not `.env.example`.

Paths in `.env` can use `${HOME}` and other environment variables. Don't use `~`: Docker Compose doesn't expand it.

### Build settings (`build.sh`)

| Setting | Default | Meaning |
|---|---|---|
| `LLAMA_SRC` | empty | Path to a local llama.cpp checkout to build. `build.sh` copies its tracked files as they are, uncommitted edits included, and never writes to it. Fetch its release tags first (`git fetch upstream --tags`, where `upstream` is your remote for ggml-org/llama.cpp): `git pull` doesn't fetch tags, and the newest tag picks the web UI version. Empty: clone `LLAMA_REF` from https://github.com/ggml-org/llama.cpp. |
| `LLAMA_REF` | `master` | Branch or release tag (e.g. `b12345`) to clone when `LLAMA_SRC` is empty. |
| `CUDA_VERSION` | `12.8.1` | CUDA version of the image. Must be 12.x, and at most what your driver supports. See [Driver and CUDA compatibility](#driver-and-cuda-compatibility). |
| `CUDA_ARCHITECTURES` | `70` | GPU architectures to compile for. See [GPU architectures](#gpu-architectures). |

Changing a build setting takes effect at the next `./build.sh`, then `./launch.sh`.

### Run settings (`launch.sh`, `compose.yaml`)

| Setting | Default | Meaning |
|---|---|---|
| `HF_CACHE` | `$HF_HUB_CACHE`, else `$HF_HOME/hub`, else `~/.cache/huggingface/hub` | The Hugging Face hub cache on this machine, mounted read-only. It must be the directory `hf download` writes to; the default follows the same rules as `hf`. |
| `MODELS_PRESET` | `./models.ini` | The model presets file, mounted read-only. |
| `KV_SLOTS` | `~/.cache/llama.cpp/kv-slots` | Directory for saved slot KV caches (the `/slots/save` and `/slots/restore` API). `launch.sh` creates it. |
| `API_KEYS` | `~/.config/llama.cpp/api-keys` | API keys, one per line. Every request must send one (`Authorization: Bearer <key>`). `launch.sh` refuses to start without it. |
| `BIND` | `127.0.0.1:9931` | Host address and port for the server. `127.0.0.1` allows connections from this machine only; `0.0.0.0:9931` from any machine that can reach it. |
| `USER_UID`, `USER_GID` | empty (your user) | User and group the server runs as. Empty: `launch.sh` uses `id -u` and `id -g`, so the server can read your model cache and key file. |

Changing a run setting takes effect at the next `./launch.sh`.

## API key

Every request to the server must send an API key, as `Authorization: Bearer <key>` (OpenAI clients) or `x-api-key: <key>` (Anthropic clients). The server reads its keys from the file in the `API_KEYS` setting, one key per line, and `launch.sh` won't start without it. To generate a random key and store it there (set `API_KEYS` here to the same path as in `.env`):

```bash
API_KEYS=~/.config/llama.cpp/api-keys
mkdir -p "$(dirname "$API_KEYS")"
openssl rand -hex 32 > "$API_KEYS"
chmod 600 "$API_KEYS"    # readable only by you
```

To add a key for another person or client, append a line (`openssl rand -hex 32 >> "$API_KEYS"`), then run `./reload.sh`. To revoke one, delete its line and run `./reload.sh`.

## GPU architectures

`CUDA_ARCHITECTURES` sets which GPUs the image has compiled code for. The number is the GPU's compute capability without the dot; `nvidia-smi --query-gpu=name,compute_cap --format=csv` shows it.

| Value | For | Notes |
|---|---|---|
| `70` (default) | V100 | Smallest image, fastest build. Doesn't run on other GPUs. |
| `86` | RTX 3090 (and other RTX 30xx) | Doesn't run on a V100. |
| `"70;86"` | V100 and RTX 3090 | Quotes needed for the semicolon. Any list works. |
| `all-major` or `all` | every GPU CUDA 12 supports | Much slower build and a larger image. |
| empty | llama.cpp's default list | Native code for recent GPUs (RTX 30xx and newer); older GPUs such as the V100 get only PTX, which the driver compiles on first use: slow first start, and it needs a driver at least as new as `CUDA_VERSION`. |

When `CUDA_ARCHITECTURES` is set, llama.cpp also tunes its CPU code for the machine that builds the image (`GGML_NATIVE`), so build on the machine that runs it. When it's empty, the CPU code is generic (`GGML_NATIVE=OFF`).

## Driver and CUDA compatibility

- The image brings its own CUDA (the version in `CUDA_VERSION`). The host supplies only the NVIDIA driver; you don't need CUDA installed on the host.
- The image's CUDA version must be at most the "CUDA Version" that `nvidia-smi` shows in its top-right corner. That number is the newest CUDA your driver supports, not something installed.
- CUDA 12.x images also run on older drivers from the CUDA 12 era (driver 525 or newer), through CUDA's minor-version compatibility. This works only for GPU code compiled ahead of time for your GPU, which is what `CUDA_ARCHITECTURES=70` gives a V100. It does not work for PTX compiled by the driver on first use (the empty setting on a V100): then the driver must support `CUDA_VERSION` itself.
- The image uses CUDA 12 because CUDA 13 dropped the V100 (Volta). The driver side is ending too: driver branch R580 is the last that supports Volta (and Maxwell and Pascal); keep a V100 machine on a 580 driver.
- To use an older CUDA, set for example `CUDA_VERSION=12.4.1` in `.env` and run `./build.sh` again. Any 12.x version with an `nvidia/cuda:<version>-devel-ubuntu24.04` image works.

## Build the image

```bash
./build.sh
```

This clones llama.cpp (or copies `LLAMA_SRC`), compiles `llama-server`, and tags the image `llama-app/llama-server:latest` (and `llama-app/llama-server:<commit>`). Run it again to update llama.cpp, then `./launch.sh` to use the new image.

## Launch

```bash
./launch.sh
docker compose logs -f llama     # follow the server log (Ctrl-C to stop following)
docker compose ps                # status; "healthy" once it's ready
```

The server keeps running in the background and starts again after a reboot, until you stop it.

## Download a model from Hugging Face

Models are downloaded on the host with `hf download` into the Hugging Face cache (`HF_CACHE`). Use `--include` to download one quantization instead of the whole repo:

```bash
# Small model for testing (0.8 GiB):
hf download ggml-org/Qwen3.5-0.8B-GGUF --include 'Qwen3.5-0.8B-Q8_0.gguf'

# A large model, split into several files in a folder (UD-IQ4_XS: 87 GiB):
hf download unsloth/Qwen3.8-Flash-Next-GGUF --include 'UD-IQ4_XS/*'
```

Browse a repo's files on its Hugging Face page (e.g. https://huggingface.co/unsloth/Qwen3.8-Flash-Next-GGUF/tree/main) to choose a quantization that fits your GPU memory, and system memory for what doesn't fit.

Then run `./reload.sh`: the server lists new models after a restart. Each model is listed as `<user>/<repo>:<quantization>`, e.g. `ggml-org/Qwen3.5-0.8B-GGUF:Q8_0`. The name can differ from the file or folder name (the `UD-IQ4_XS` folder above is listed as `unsloth/Qwen3.8-Flash-Next-GGUF:IQ4_XS`), so check `/v1/models` (see [Test it with curl](#test-it-with-curl)) or the server log for the exact names.

## Edit the model presets (`models.ini`)

Every model in the cache is available without an entry in `models.ini`. A section named after a model changes its settings; the `[*]` section applies to all models. Keys are `llama-server` options without the leading dashes:

```ini
[*]
ctx-size = 16384

[ggml-org/Qwen3.5-0.8B-GGUF:Q8_0]
ctx-size = 32768
temp = 0.7
```

`docker run --rm --gpus all llama-app/llama-server --help` lists every option. See also the [router mode documentation](https://github.com/ggml-org/llama.cpp/blob/master/tools/server/README.md) (section "Using multiple models").

## Reload after editing

```bash
./reload.sh
```

This restarts the server so it reads `models.ini` (and the model cache) again. Loaded models are unloaded and load again on their next request.

## Test it with curl

```bash
KEY=$(head -1 ~/.config/llama.cpp/api-keys)
curl -s http://127.0.0.1:9931/v1/models -H "Authorization: Bearer $KEY"
curl -s http://127.0.0.1:9931/v1/chat/completions -H "Authorization: Bearer $KEY" \
    -H 'Content-Type: application/json' \
    -d '{"model": "ggml-org/Qwen3.5-0.8B-GGUF:Q8_0", "messages": [{"role": "user", "content": "Say hello."}]}'
```

The first request for a model loads it, which takes a while. Other OpenAI-compatible clients work with base URL `http://127.0.0.1:9931/v1` and an API key from the key file.

## Smoke test

`./smoke-test.sh` runs the checks above against a built image by itself: it starts the image as a separate container on port 9931 with a throwaway API key, checks that requests without a key or with a wrong key get `401`, that `/v1/models` lists the test model and that a chat completion returns text, then stops and removes the container. The model must already be in `HF_CACHE` (default `ggml-org/Qwen3.5-0.8B-GGUF:Q8_0`, see [Download a model](#download-a-model-from-hugging-face)). Stop the service first (`docker compose down`): the port must be free. Options, as environment variables: `SMOKE_IMAGE` (default `llama-app/llama-server:latest`), `SMOKE_MODEL`, `SMOKE_PORT`, `SMOKE_GPUS` (default `all`). Exit status 0 means every check passed.

## Stop

```bash
docker compose down
```

## Ollama models incompatibility

The Ollama model store and the Hugging Face cache use different layouts, so this setup can't use models downloaded with Ollama; download them again with `hf download`. To read more, search for e.g. "ollama model storage vs huggingface hub cache gguf".

## Files

| File | Purpose |
|---|---|
| `.env.example` | Example settings; copy to `.env`. |
| `.env` | Your settings (not in git). |
| `build.sh` | Builds the image from llama.cpp (a local checkout or a fresh clone). |
| `Dockerfile` | How the image is built: compiles `llama-server` with CUDA in a CUDA 12 image. |
| `compose.yaml` | The `llama` service: router mode, GPUs, mounts, port, API keys. |
| `launch.sh` | Checks the API key file, creates the slots directory, starts the service. |
| `reload.sh` | Restarts the service after editing `models.ini` or downloading a model. |
| `smoke-test.sh` | Tests a built image: API-key rejection, `/v1/models`, a chat completion. |
| `models.ini` | Model presets: per-model settings for router mode. |
| `LICENSE` | MIT license. |

## License

MIT; see `LICENSE`.
