# GPU-Accelerated Ollama & Open WebUI inside Podman on Apple Silicon (M-Series)

This repository contains a highly optimized, dual-stage `Dockerfile` and a declarative `podman-compose.yml` stack to run **Ollama with full GPU acceleration (Metal via Vulkan/Venus)** alongside **Open WebUI** on Apple Silicon (M1/M2/M3/M4) using **Podman Desktop** and **libkrun**.

Normally, containers on macOS are restricted to pure CPU inference. This configuration utilizes `libkrun` paravirtualization to expose the host's Apple Silicon GPU as a virtual Vulkan device (`Virtio-GPU Venus`) inside the container, offering full GPU execution and massive context capabilities.

---

---

## 🏗️ Hardware Architecture & Prereqs

* **Host:** Apple Silicon Mac (Tested on M3 Pro, 36GB Unified Memory).
* **Virtualization Provider:** `libkrun` (Provides the vGPU abstraction).
* **Container Runtime:** Podman Desktop (Remote client mapping to a headless Fedora/EPEL micro-VM).
* **Base OS inside Container:** Fedora 41 ARM64 + `slp/mesa-krunkit` drivers.
* **Ollama Version:** `v0.31.1` (Built from source to couple the Vulkan shared libraries).
* **UI Interface:** Open WebUI (Main branch, connected via internal `ai-network`).
* **Memory Service:** MCP Memory Service for context management.

---

## 🛠️ Step 1: Host Machine Setup (macOS)

Standard Podman machines use Apple's Virtualization.framework without GPU support. We must replace it with `libkrunkit`.

1. **Install krunkit via Homebrew:**
   ```bash
   brew tap slp/krunkit
   brew install krunkit
   ```

2. **Configure Podman to use libkrun:**
   ```bash
   export CONTAINERS_MACHINE_PROVIDER="libkrun"
   brew install podman
   ```

3. **Initialize the VM Resource Allocation:**
   Using the built-in automation, initialize the machine allocating **6 CPUs, 20GB RAM, and 70GB Disk Space** to comfortably load up to 32B models:
   ```bash
   make init
   ```

4. **Boot the VM:**
   ```bash
   make start
   ```

5. **Verify GPU Passthrough on Host VM:**
   Ensure the virtualized render node (`/dev/dri`) is generated inside the active machine environment:
   ```bash
   podman machine ssh ls -l /dev/dri
   # You should explicitly see 'card0' and 'renderD128'
   ```

---

## 📦 Step 2: Build the Container Environment

The included Dockerfile is a **dual-stage build**. It compiles both the core CPU foundations and the standalone Vulkan compute runners sequentially. This fulfills Ollama's internal bootstrapping requirements and prevents container launch crashes.

Build the GPU-accelerated Ollama image using the Makefile rule:
```bash
make build
```

---

## 🚀 Step 3: Launch the Stack via Podman Compose

Instead of fragile, multi-line command flags, the environment utilizes a declarative compose runtime. To map the GPU handshake with the host, the engine relies on container privileges, shared IPC memory blocks, and SELinux label overrides.

Launch both **Ollama**, **Open WebUI**, and **MCP Memory Service** instantly with a single command:
```bash
make up
```

Once running:
* **Ollama API** is exposed locally on port `11434`.
* **Open WebUI Dashboard** is live and accessible on **`http://localhost:3000`**.
* **MCP Memory Service** is available on **`http://localhost:3001`**.

To cleanly stop the containers at the end of your session and shut down the machine to preserve Mac battery life, simply run:
```bash
make stop
```

---

## 🖥️ Alternative: Managing via Podman Desktop GUI

If you prefer navigating the stack visually inside the **Podman Desktop GUI** instead of using the terminal shell:

1. **Containers / Pods Tab:** You will see your active `ai-engine`, `open-webui`, and `mcp-memory` services bundled neatly inside a compose architecture or standalone pods.
2. **Logs Tab:** Click on the `ai-engine` container to inspect the execution pipeline. You can visually witness `library=Metal name=Vulkan0` claim the model layers.
3. **Terminal Tab:** You can interactively log directly into the running instance to perform live system health checks without touching macOS Terminal.

---

## 🔍 Step 4: Verification & Diagnostics

### 1. Verify Virtual GPU Mapping
Access the container shell to check if the internal graphics pipeline is bound to your M-series core:
```bash
podman exec -it ai-engine vulkaninfo --summary
```
**Expected Output:**
```text
GPU0:
        apiVersion         = 1.2.0
        driverVersion      = 24.2.8
        deviceName         = Virtio-GPU Venus (Apple M3 Pro)
        driverName         = venus
```

### 2. Verify VRAM Scaling and Discovery
Inspect the initial bootstrap log sequences:
```bash
podman logs ai-engine
```
**Expected Output:**
```text
level=INFO source=routes.go:2023 msg="Listening on [::]:11434 (version 0.31.1)"
level=INFO source=runner.go:60 msg="discovering available GPUs..."
level=INFO source=types.go:32 msg="inference compute" id=0 library=Metal name=Vulkan0 description="Virtio-GPU Venus (Apple M3 Pro)" total="36.0 GiB" available="36.0 GiB"
level=INFO source=routes.go:2073 msg="vram-based default context" total_vram="72.0 GiB"
```

### 3. Verify Live Execution Hardware Load
Trigger a live generation inside the shell environment:
```bash
podman exec -it ai-engine ollama run llama3.2
```
While processing, inspect active system state mappings (`/api/ps`) to guarantee total hardware offloading:
```text
NAME               ID              SIZE     PROCESSOR    CONTEXT    
llama3.2:latest    a80c4f17acd5    2.9 GB   100% GPU     131072     
```

---

## 💡 Troubleshooting Reference

* **Error: `vkCreateInstance failed with ERROR_OUT_OF_HOST_MEMORY`**
  * *Cause:* Version mismatch drift or software rasterizer fallback (`llvmpipe`) overriding target runtimes.
  * *Fix:* Handled by injecting explicit Vulkan 1.3 architecture mapping onto `virtio_icd.aarch64.json` and anchoring system drivers via `MESA_VK_VERSION_OVERRIDE=1.3`.
* **Error: `group-add keep-groups option not supported in remote mode`**
  * *Cause:* Host is macOS, which lacks native Linux kernel matching layers.
  * *Fix:* Fixed by mapping fixed `video` (39) and `render` (107) system group configurations onto the user identity during compile-time inside the Dockerfile.
* **Error: `llama-server binary notfound`**
  * *Cause:* Missing default architecture targets expected by Ollama's Go backend on startup.
  * *Fix:* Completely automated in this setup by compiling sequential presets (`--preset cpu` and `--preset vulkan`) into standard `/usr/lib/ollama` workspaces.

---

## 📄 License
This configuration framework is provided as-is under the MIT License. Ollama, Open WebUI, and `llama.cpp` retain their respective upstream open-source licenses.