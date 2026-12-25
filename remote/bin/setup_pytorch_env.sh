#!/usr/bin/env bash
#
# Sets up a PyTorch environment on a Lambda Cloud instance launched from the
# gpu-base-24-04 image, verifies that PyTorch can use the GPU, and starts
# JupyterLab.
#
# The image provides Ubuntu 24.04, Python 3.12 and the NVIDIA driver, but no
# PyTorch and no Jupyter, so both are installed into a virtual environment.
#
# Usage, as the default "ubuntu" user (not root):
#     bash setup_pytorch_env.sh
#
# Safe to run again: the environment is reused and Jupyter is restarted.

set -euo pipefail

VENV_DIR="${VENV_DIR:-$HOME/pytorch-venv}"
JUPYTER_PORT="${JUPYTER_PORT:-8888}"
JUPYTER_ROOT="${JUPYTER_ROOT:-$HOME}"
JUPYTER_LOG="${JUPYTER_LOG:-$HOME/jupyter.log}"

TORCH_VERSION="2.16.0"
# No torchvision release came out with torch 2.16.0. torchvision 0.29 is ABI
# stable against torch 2.14 and later, and 0.29.2 is its newest release.
TORCHVISION_VERSION="0.29.2"
# The torch 2.16.0 wheel on PyPI is built against CUDA 13.2, like 2.15.0, and
# CUDA 13 needs driver 580 or newer.
MIN_NVIDIA_DRIVER=580
# 4.7.0 was published on 2026-12-14; 4.6 is the settled release line.
JUPYTERLAB_SPEC="jupyterlab>=4.6,<4.7"

log() { printf '\n==> %s\n' "$*"; }
die() { printf '\nERROR: %s\n' "$*" >&2; exit 1; }

[[ $EUID -ne 0 ]] || die "Run this as the ubuntu user, not as root. It calls sudo itself where needed."

# ---------------------------------------------------------------------------
log "Setting up some aliases in ~/.bashrc..."
# ---------------------------------------------------------------------------
cat << 'EOF' >> ~/.bashrc
alias ..='cd ..'
alias cls='clear'
alias av='pushd ~/atlasvision > /dev/null'
alias c='pushd ~/atlasvision/code > /dev/null'
alias d='pushd ~/atlasvision/data > /dev/null'

alias l='eza -l'
alias ll='eza -l -a'
alias ls=eza
alias cat='batcat -p'
alias md='mdcat -p'

EOF

# ---------------------------------------------------------------------------
log "Checking the NVIDIA driver"
# ---------------------------------------------------------------------------
# Done first so an unusable driver is reported before several GB are downloaded.
command -v nvidia-smi >/dev/null || die "nvidia-smi not found. Is this a GPU instance on the gpu-base-24-04 image?"
driver_version="$(nvidia-smi --id=0 --query-gpu=driver_version --format=csv,noheader)" \
  || die "nvidia-smi could not query the GPU."
[[ $driver_version =~ ^([0-9]+)\. ]] || die "Unexpected NVIDIA driver version: '$driver_version'"
echo "NVIDIA driver $driver_version"
if (( BASH_REMATCH[1] < MIN_NVIDIA_DRIVER )); then
  die "PyTorch $TORCH_VERSION is built against CUDA 13, which needs NVIDIA driver $MIN_NVIDIA_DRIVER or newer. This instance has $driver_version."
fi

# ---------------------------------------------------------------------------
log "Creating the virtual environment in $VENV_DIR"
# ---------------------------------------------------------------------------
if ! python3 -c 'import ensurepip' 2>/dev/null; then
  # Ubuntu ships the venv bootstrap in a separate package. A new instance may
  # still be running its own apt jobs, so wait for the package lock.
  sudo apt-get -o DPkg::Lock::Timeout=300 update
  sudo DEBIAN_FRONTEND=noninteractive apt-get -o DPkg::Lock::Timeout=300 install -y python3-venv
fi
python3 -m venv "$VENV_DIR"
"$VENV_DIR/bin/python" -m pip install --upgrade pip

# ---------------------------------------------------------------------------
log "Installing PyTorch $TORCH_VERSION and the other packages"
# ---------------------------------------------------------------------------
# One pip run, so every package is resolved against the pinned torch. On Linux
# the torch wheel from PyPI is the CUDA build and brings its own CUDA libraries.
#
# 1. Tensorflow is being installed without CUDA support so there are no conflicts 
#    with the PyTorch install (you need "pip install tensorflow[and-cuda]" to 
#    bring in cuda support).
# 2. For Raschka code: 
#    - Pin "tokenizers" to 0.21.2 because the latest version has a bug that causes 
#      it to fail with Raschka code. 
#    - This will cause transformers to be 4.55.4 which causes other problems.
# 3. For non-Raschka code, the latest versions of tokenizers and transformers are used.
"$VENV_DIR/bin/python" -m pip install \
  "torch==$TORCH_VERSION" \
  "torchvision==$TORCHVISION_VERSION" \
  tensorflow \
  matplotlib \
  seaborn \
  python-dotenv \
  onnx \
  onnxscript \
  ai-edge-model-explorer \
  numpy \
  datasets \
  transformers \
  accelerate \
  bitsandbytes \
  tokenizers \
  tiktoken \
  tensorboard \
  ipywidgets \
  ultralytics-thop \
  scikit-learn \
  nvitop \
  gpustat \
  "$JUPYTERLAB_SPEC"

# ---------------------------------------------------------------------------
log "Verifying that PyTorch can use CUDA"
# ---------------------------------------------------------------------------
"$VENV_DIR/bin/python" - <<'PY' || die "CUDA verification failed. Jupyter was not started."
import sys

import torch
import torchvision

print(f"torch        {torch.__version__} (built for CUDA {torch.version.cuda})")
print(f"torchvision  {torchvision.__version__}")

if not torch.cuda.is_available():
    sys.exit("torch.cuda.is_available() returned False")

for i in range(torch.cuda.device_count()):
    print(f"GPU {i}        {torch.cuda.get_device_name(i)}")

# is_available() only shows that the driver answered. Run real work on the GPU,
# including one of torchvision's compiled ops, to prove the libraries load.
x = torch.rand(1024, 1024, device="cuda")
if not torch.isfinite((x @ x).sum()).item():
    sys.exit("A matrix multiply on the GPU gave a non-finite result")

from torchvision.ops import nms

boxes = torch.tensor(
    [[0.0, 0.0, 10.0, 10.0], [1.0, 1.0, 11.0, 11.0], [50.0, 50.0, 60.0, 60.0]],
    device="cuda",
)
scores = torch.tensor([0.9, 0.8, 0.7], device="cuda")
if nms(boxes, scores, iou_threshold=0.5).tolist() != [0, 2]:
    sys.exit("torchvision.ops.nms gave the wrong result on the GPU")

print("CUDA is available and working.")
PY

# ---------------------------------------------------------------------------
log "Starting JupyterLab on port $JUPYTER_PORT"
# ---------------------------------------------------------------------------
jupyter="$VENV_DIR/bin/jupyter"

# Stop the server left by an earlier run of this script, if there is one.
"$jupyter" server stop "$JUPYTER_PORT" >/dev/null 2>&1 || true

# Lambda's firewall only admits SSH by default, so listen on localhost and reach
# the server through an SSH tunnel. port_retries=0 makes Jupyter fail instead of
# quietly moving to another port. nohup keeps it running after you log out.
nohup "$jupyter" lab \
  --no-browser \
  --ip=127.0.0.1 \
  --port="$JUPYTER_PORT" \
  --ServerApp.port_retries=0 \
  --ServerApp.root_dir="$JUPYTER_ROOT" \
  >"$JUPYTER_LOG" 2>&1 </dev/null &
jupyter_pid=$!

# Wait until the process just started, and not some other Jupyter server,
# reports that it is up.
url=""
for _ in $(seq 1 60); do
  url="$("$jupyter" server list --json 2>/dev/null | "$VENV_DIR/bin/python" -c '
import json, sys

for line in sys.stdin:
    server = json.loads(line)
    if server["pid"] == int(sys.argv[1]):
        print(server["url"] + "?token=" + server["token"])
' "$jupyter_pid" || true)"
  [[ -z $url ]] || break
  kill -0 "$jupyter_pid" 2>/dev/null || break
  sleep 1
done

if [[ -z $url ]]; then
  tail -n 30 "$JUPYTER_LOG" >&2 || true
  die "JupyterLab did not start. The full log is in $JUPYTER_LOG"
fi

cat <<EOF

JupyterLab is running (PID $jupyter_pid, log in $JUPYTER_LOG).

On your own computer, open a tunnel to this instance:

    ssh -N -L ${JUPYTER_PORT}:localhost:${JUPYTER_PORT} ubuntu@<instance-ip>

then open this address in your browser:

    $url

To stop Jupyter:         $jupyter server stop $JUPYTER_PORT
To use the environment:  source $VENV_DIR/bin/activate


EOF

# ---------------------------------------------------------------------------
log "Starting TensorBoard on port 6006"
# ---------------------------------------------------------------------------
tensorboard="$VENV_DIR/bin/tensorboard"

# Stop the server left by an earlier run of this script, if there is one, so
# port 6006 is free.
pkill -f "$tensorboard" || true

# Like Jupyter, it listens on localhost only and is reached through an SSH
# tunnel. nohup keeps it running after you log out.
nohup "$tensorboard" \
  --logdir /home/ubuntu/runs \
  --port 6006 \
  >/tmp/tensorboard.out 2>/tmp/tensorboard.err </dev/null &
echo "TensorBoard is running (PID $!, output in /tmp/tensorboard.out and /tmp/tensorboard.err)."

# ---------------------------------------------------------------------------
log "Installing some useful command-line tools..."
# ---------------------------------------------------------------------------
sudo apt-get update && sudo apt-get install -y eza bat fd-find nvtop btop

# ---------------------------------------------------------------------------
log "Installing uv..."
# ---------------------------------------------------------------------------
curl -LsSf https://astral.sh/uv/install.sh | sh

# ---------------------------------------------------------------------------
log "Installing Claude..."
# ---------------------------------------------------------------------------
curl -fsSL https://claude.ai/install.sh | bash

# ---------------------------------------------------------------------------
log "Installing mdcat..."
# ---------------------------------------------------------------------------
# The installer sits next to this script; toremote.sh copies both.
bash "$(dirname "${BASH_SOURCE[0]}")/install_mdcat.sh"

# ---------------------------------------------------------------------------
log "ALL DONE!"
# ---------------------------------------------------------------------------
