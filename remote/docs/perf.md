MONITORING GPU MACHINE PERFORMANCE THROUGH THE TERMINAL
=======================================================

To monitor a GPU machine in real time from the terminal, use nvidia-smi
(pre-installed with NVIDIA drivers) for quick built-in checks, or nvtop / nvitop
for an interactive, visual dashboard.


1. BUILT-IN NVIDIA CLI (nvidia-smi)
-----------------------------------------------------------------------
If you are SSH'd into a Linux cloud instance (such as Lambda, RunPod, or
Vast.ai), nvidia-smi works out of the box without installing extra packages.

* Live updating dashboard
  Refresh the standard summary table every second:
    watch -n 1 nvidia-smi
  (Alternatively, run `nvidia-smi --loop=1` for continuous scrolling output.)

* Device telemetry stream
  View compact, scrolling metrics for power, temperature, SM/memory utilization,
  and clock speeds:
    nvidia-smi dmon -s pucm

* Per-process GPU utilization
  See which specific PID is consuming compute and memory bandwidth:
    nvidia-smi pmon -s um -d 1

* Log metrics to a CSV file
  Record background performance during a training run:
    nvidia-smi --query-gpu=timestamp,index,utilization.gpu,utilization.memory,memory.used,temperature.gpu,power.draw --format=csv -l 5 > gpu_metrics.csv


2. INTERACTIVE TERMINAL DASHBOARDS (RECOMMENDED FOR TRAINING)
-----------------------------------------------------------------------
For long training runs or multi-GPU debugging, interactive htop-style tools are
much easier to read than raw nvidia-smi tables.

* nvtop
  Best For: Real-time rolling graphs of GPU/VRAM usage, temperature, and power
            across NVIDIA, AMD, and Intel GPUs.
  Install:  sudo apt update && sudo apt install -y nvtop
  Run:      nvtop

* nvitop
  Best For: Rich NVIDIA-specific monitoring that combines GPU metrics with
            CPU/RAM usage and process trees in Python.
  Install:  pip install nvitop  (or: uvx nvitop)
  Run:      nvitop

* gpustat
  Best For: Ultra-compact, single-line-per-GPU snapshots for quick status checks
            or shell scripts.
  Install:  pip install gpustat
  Run:      gpustat -i 1


3. MONITORING FULL MACHINE HEALTH (CPU, RAM, DISK, NETWORK)
-----------------------------------------------------------------------
GPU training bottlenecks often come from data loading (CPU or disk I/O) rather
than the GPU itself. Pair your GPU monitor with btop (or htop) in a split tmux
pane:

  sudo apt install -y btop
  btop


4. OTHER HARDWARE (AMD, INTEL, & APPLE SILICON)
-----------------------------------------------------------------------
* AMD GPUs (Linux)
  Use `radeontop` (`sudo apt install radeontop`) or `rocm-smi` if ROCm drivers
  are installed.

* Intel GPUs (Linux)
  Use `sudo intel_gpu_top` (from the `intel-gpu-tools` package).

* Apple Silicon (macOS)
  Run `sudo powermetrics --samplers gpu_power -i 1000` for native terminal
  telemetry, or install `asitop` / `macmon` for an nvtop-style view.

