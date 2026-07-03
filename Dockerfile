# ============================================================================
# Ollama v0.31.1 - GPU Accelerated Build for Apple Silicon (M-Series)
# Platform: macOS / Podman with libkrun paravirtualization
#
# Strategy:
# - Native multi-stage build using Fedora 41 ARM64 base
# - Sequential CMake compilation (CPU baseline + Vulkan/Venus optimization)
# - Dynamic semantic version patch inside Go codebase prior to compilation
# - Lock upstream drivers via Sergio Lopez's mesa-krunkit EPEL-9 repository
# ============================================================================

##############################################################################
# STAGE 1: BUILDER
##############################################################################
FROM fedora:41 AS builder

ARG OLLAMA_VERSION=v0.31.1
ARG GO_VERSION=1.23.4

# Install all mandatory C++ tools, compilers, and Vulkan development headers
RUN dnf -y update && \
    dnf install -y \
        git \
        cmake \
        ninja-build \
        clang \
        lld \
        gcc \
        gcc-c++ \
        glslc \
        make \
        python3 \
        curl \
        tar \
        libxkbcommon \
        libxcb \
        libX11 \
        pkgconf-pkg-config \
        vulkan-loader \
        vulkan-loader-devel \
        vulkan-headers \
        vulkan-tools \
        spirv-tools \
        spirv-headers-devel \
        glslang \
        --skip-unavailable && \
    dnf clean all

# Fetch and unpack the official Go ARM64 toolchain
RUN curl -fsSL https://go.dev/dl/go${GO_VERSION}.linux-arm64.tar.gz \
    | tar -C /usr/local -xz

ENV PATH="/usr/local/go/bin:${PATH}"
ENV CC=clang
ENV CXX=clang++

WORKDIR /src

# Clone the targeted stable Ollama tag
RUN git clone \
    --branch ${OLLAMA_VERSION} \
    --depth 1 \
    https://github.com/ollama/ollama.git .

# Build step 1: Compile the mandatory CPU baseline runner
RUN cmake -S llama/server -B build/cpu --preset cpu && \
    cmake --build build/cpu --parallel $(nproc) && \
    cmake --install build/cpu --component llama-server --strip

# Build step 2: Compile the accelerated Vulkan runner for the M-series GPU
RUN cmake -S llama/server -B build/vulkan --preset vulkan && \
    cmake --build build/vulkan --parallel $(nproc) && \
    cmake --install build/vulkan --component llama-server --strip

# Build step 3: Extract the raw semver string and patch the Go entrypoint
RUN OLLAMA_SEMVER=$(echo "${OLLAMA_VERSION}" | sed 's/^v//') && \
    sed -i "s/\"0.0.0\"/\"${OLLAMA_SEMVER}\"/g" version/version.go

# Build step 4: Compile the main Go application binary
RUN go build -v -o ollama .


##############################################################################
# STAGE 2: RUNTIME
##############################################################################
FROM fedora:41

# Install core utilities and network dependencies
RUN dnf -y install --allowerasing \
    curl \
    procps-ng \
    zstd \
    ca-certificates && \
    dnf clean all

# Seed the default upstream Vulkan components to satisfy system-level dependencies
RUN dnf -y install \
    mesa-vulkan-drivers \
    vulkan-loader \
    vulkan-tools && \
    dnf clean all

# Inject the specialized Copr repository tracking custom libkrun vGPU backends
RUN curl -L \
  https://copr.fedorainfracloud.org/coprs/slp/mesa-krunkit/repo/epel-9/slp-mesa-krunkit-epel-9.repo \
  -o /etc/yum.repos.d/slp-mesa-krunkit.repo && \
  rpm --import https://download.copr.fedorainfracloud.org/results/slp/mesa-krunkit/pubkey.gpg

# Force the release variable configuration from Fedora 41 to look at EPEL-9
RUN sed -i 's/\$releasever/9/g' /etc/yum.repos.d/slp-mesa-krunkit.repo

RUN dnf -y makecache

# Force downgrade to lock stable, paravirtualization-friendly Venus drivers
RUN dnf -y downgrade \
    mesa-vulkan-drivers-*.el9 \
    vulkan-loader-*.el9 \
    vulkan-tools-*.el9 \
    --allowerasing && \
    dnf clean all

# Map specific system group identities to enable seamless device execution
RUN groupadd -f -g 39 video && \
    groupadd -f -g 107 render && \
    usermod -aG video,render root

# Initialize internal execution paths for target v0.31.1 layouts
RUN mkdir -p /usr/lib/ollama && \
    mkdir -p /usr/local/lib/ollama

# Copy binaries and compiled build artifacts directly out of the builder context
COPY --from=builder /src/ollama /usr/local/bin/ollama
COPY --from=builder /src/dist/lib/ollama/ /usr/lib/ollama/
COPY --from=builder /src/dist/lib/ollama/ /usr/local/lib/ollama/

# Flatten the structure by copying the heavy Vulkan shared library out of its subfolder
RUN cp -f /usr/lib/ollama/vulkan/libggml-vulkan.so /usr/lib/ollama/libggml-vulkan.so && \
    cp -f /usr/lib/ollama/vulkan/libggml-vulkan.so /usr/local/lib/ollama/libggml-vulkan.so

# Write a rigid, absolute ICD configuration file targeting the VirtIO Venus platform
RUN mkdir -p /usr/share/vulkan/icd.d/ && \
    echo -e '{\n    "ICD": {\n        "api_version": "1.3.305",\n        "library_path": "/usr/lib64/libvulkan_virtio.so"\n    },\n    "file_format_version": "1.0.0"\n}' > /usr/share/vulkan/icd.d/virtio_icd.aarch64.json

# Environment variables for system runtime discovery
ENV VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/virtio_icd.aarch64.json
ENV LD_LIBRARY_PATH=/usr/lib64:/usr/lib/ollama:/usr/lib/ollama/vulkan:/usr/local/lib/ollama:/usr/local/lib/ollama/vulkan:$LD_LIBRARY_PATH

# Core parameters to trick the container into running Metal on Vulkan 1.2
ENV OLLAMA_HOST=0.0.0.0:11434
ENV OLLAMA_VULKAN=1
ENV OLLAMA_IGPU_ENABLE=1
ENV MESA_VK_VERSION_OVERRIDE=1.3
ENV OLLAMA_LLM_LIBRARY=vulkan
ENV GGML_VULKAN=1

# Permanent directory setup for internal model persistent storage
RUN mkdir -p /root/.ollama

EXPOSE 11434

ENTRYPOINT ["/usr/local/bin/ollama", "serve"]
