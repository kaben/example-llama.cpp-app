# llama-server (llama.cpp) with CUDA, for router mode. Built by build.sh; see README.md.
# Build context: an export of a llama.cpp checkout's tracked files (build.sh makes it), not this repo.

# CUDA 12.x: CUDA 13 dropped Volta (V100). See README.md, "Driver and CUDA compatibility".
ARG CUDA_VERSION=12.8.1

FROM nvidia/cuda:${CUDA_VERSION}-devel-ubuntu24.04 AS build
RUN apt-get update && apt-get install -y --no-install-recommends \
        cmake ninja-build build-essential libssl-dev ca-certificates \
    && rm -rf /var/lib/apt/lists/*
WORKDIR /src
COPY . .
# GPU code to compile: 70 = V100, 86 = RTX 3090, "70;86" = both, all-major or all = every GPU this
# CUDA supports (slow build). Empty = llama.cpp's default list (GGML_NATIVE=OFF; V100 gets PTX only).
ARG CUDA_ARCHITECTURES=70
# Web UI version to download (the checkout's latest release tag, e.g. b12345); build.sh sets it.
# The export has no git metadata, so without it the build downloads the "latest" UI.
ARG HF_UI_VERSION=
ARG LLAMA_COMMIT=unknown
ARG CUDA_VERSION
# With architectures given, GGML_NATIVE stays at its default (ON), which also tunes the CPU code
# for the machine that builds the image. Build on the machine that runs it.
# libcuda.so.1 comes from the host driver at run time, so allow it to be unresolved at link time.
RUN if [ -n "$CUDA_ARCHITECTURES" ]; then arch="-DCMAKE_CUDA_ARCHITECTURES=$CUDA_ARCHITECTURES"; \
    else arch="-DGGML_NATIVE=OFF"; fi \
    && cmake -S . -B build -G Ninja \
        -DCMAKE_BUILD_TYPE=Release \
        -DGGML_CUDA=ON \
        "$arch" \
        -DLLAMA_BUILD_TESTS=OFF \
        -DLLAMA_BUILD_EXAMPLES=OFF \
        -DCMAKE_EXE_LINKER_FLAGS=-Wl,--allow-shlib-undefined \
    && cmake --build build --target llama-server -j "$(nproc)" \
    && mkdir -p /out/bin /out/lib \
    && cp build/bin/llama-server /out/bin/ \
    && find build -name '*.so*' -exec cp -a {} /out/lib/ \; \
    && echo "${LLAMA_COMMIT} cuda=${CUDA_VERSION} arch=${CUDA_ARCHITECTURES:-default}" > /out/LLAMA_COMMIT

FROM nvidia/cuda:${CUDA_VERSION}-runtime-ubuntu24.04
RUN apt-get update && apt-get install -y --no-install-recommends \
        libgomp1 libssl3t64 curl ca-certificates \
    && rm -rf /var/lib/apt/lists/*
COPY --from=build /out/bin/ /usr/local/bin/
COPY --from=build /out/lib/ /usr/local/lib/llama/
COPY --from=build /out/LLAMA_COMMIT /etc/llama-commit
ENV LD_LIBRARY_PATH=/usr/local/lib/llama
# The user is set at run time (compose.yaml, user:), so give any user a writable HOME.
ENV HOME=/tmp
EXPOSE 9931
ENTRYPOINT ["llama-server"]
