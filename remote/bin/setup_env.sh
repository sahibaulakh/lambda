#!/usr/bin/env bash
#
# Sets up two Python virtual environments on a Lambda Cloud instance launched
# from the gpu-base-24-04 image, verifies that each can use the GPU, and starts
# JupyterLab in one of them:
#
#     pytorch-venv     PyTorch
#     tensorflow-venv  TensorFlow and JAX
#
# The image provides Ubuntu 24.04, Python 3.12 and the NVIDIA driver, but no
# PyTorch, TensorFlow, JAX or Jupyter, so they are installed into the virtual
# environments.
#
# Usage, as the default "ubuntu" user (not root):
#     bash setup_env.sh pytorch|tensorflow
#
# Both environments are set up and verified on every run. 
#
# Safe to run again: the environments are reused and Jupyter is restarted, so
# a run with the other argument moves Jupyter to the other environment.

set -euo pipefail

PYTORCH_VENV_DIR="${PYTORCH_VENV_DIR:-$HOME/pytorch-venv}"
TENSORFLOW_VENV_DIR="${TENSORFLOW_VENV_DIR:-$HOME/tensorflow-venv}"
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
# The tensorflow[and-cuda] and jax[cuda12] extras both run on the CUDA 12
# libraries from PyPI, so the two share one copy of them. CUDA 12 works with
# any driver that is new enough for PyTorch.
TENSORFLOW_VERSION="2.22.1"
JAX_VERSION="0.12.2"
# 4.7.0 was published on 2026-12-14; 4.6 is the settled release line.
JUPYTERLAB_SPEC="jupyterlab>=4.6,<4.7"

log() { printf '\n==> %s\n' "$*"; }
die() { printf '\nERROR: %s\n' "$*" >&2; exit 1; }

# Checked before anything is installed, so a mistyped argument fails at once.
(( $# <= 1 )) || die "Expected one argument, got $#. Usage: bash setup_pytorch_env.sh pytorch|tensorflow"
JUPYTER_ENV="${1:-pytorch}"
# VENV_DIR is the environment that Jupyter and TensorBoard are started from.
case "$JUPYTER_ENV" in
  pytorch)
    VENV_DIR="$PYTORCH_VENV_DIR"
    OTHER_VENV_DIR="$TENSORFLOW_VENV_DIR"
    ;;
  tensorflow)
    VENV_DIR="$TENSORFLOW_VENV_DIR"
    OTHER_VENV_DIR="$PYTORCH_VENV_DIR"
    ;;
  *)
    die "Unknown environment '$JUPYTER_ENV'. Usage: bash setup_pytorch_env.sh pytorch|tensorflow"
    ;;
esac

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
log "Creating the virtual environments in $PYTORCH_VENV_DIR and $TENSORFLOW_VENV_DIR"
# ---------------------------------------------------------------------------
if ! python3 -c 'import ensurepip' 2>/dev/null; then
  # Ubuntu ships the venv bootstrap in a separate package. A new instance may
  # still be running its own apt jobs, so wait for the package lock.
  sudo apt-get -o DPkg::Lock::Timeout=300 update
  sudo DEBIAN_FRONTEND=noninteractive apt-get -o DPkg::Lock::Timeout=300 install -y python3-venv
fi
for venv_dir in "$PYTORCH_VENV_DIR" "$TENSORFLOW_VENV_DIR"; do
  python3 -m venv "$venv_dir"
  "$venv_dir/bin/python" -m pip install --upgrade pip
done

# ---------------------------------------------------------------------------
log "Installing PyTorch $TORCH_VERSION and the other packages in $PYTORCH_VENV_DIR"
# ---------------------------------------------------------------------------
# One pip run, so every package is resolved against the pinned torch. On Linux
# the torch wheel from PyPI is the CUDA build and brings its own CUDA libraries.
#
# 1. Tensorflow is being installed without CUDA support so there are no conflicts
#    with the PyTorch install (you need "pip install tensorflow[and-cuda]" to
#    bring in cuda support). The TensorFlow that uses the GPU is the one in
#    tensorflow-venv, set up further down.
# 2. For Raschka code: 
#    - Pin "tokenizers" to 0.21.2 because the latest version has a bug that causes 
#      it to fail with Raschka code. 
#    - This will cause transformers to be 4.55.4 which causes other problems.
# 3. For non-Raschka code, the latest versions of tokenizers and transformers are used.
"$PYTORCH_VENV_DIR/bin/python" -m pip install \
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
  scikit-image \
  nvitop \
  gpustat \
  "$JUPYTERLAB_SPEC"

# ---------------------------------------------------------------------------
log "Verifying that PyTorch can use CUDA"
# ---------------------------------------------------------------------------
"$PYTORCH_VENV_DIR/bin/python" - <<'PY' || die "PyTorch CUDA verification failed. Jupyter was not started."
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
log "Installing TensorFlow $TENSORFLOW_VERSION, JAX $JAX_VERSION and the other packages in $TENSORFLOW_VENV_DIR"
# ---------------------------------------------------------------------------
# One pip run, so TensorFlow and JAX settle on a single set of CUDA 12
# libraries. TensorFlow no longer depends on TensorBoard, so it is listed here.
"$TENSORFLOW_VENV_DIR/bin/python" -m pip install \
  "tensorflow[and-cuda]==$TENSORFLOW_VERSION" \
  "jax[cuda12]==$JAX_VERSION" \
  matplotlib \
  seaborn \
  python-dotenv \
  numpy \
  tensorboard \
  ipywidgets \
  scikit-learn \
  scikit-image \
  nvitop \
  gpustat \
  "$JUPYTERLAB_SPEC"

# ---------------------------------------------------------------------------
log "Verifying that TensorFlow can use CUDA"
# ---------------------------------------------------------------------------
# TensorFlow and JAX are checked in separate processes, because each of them
# reserves most of the GPU memory by default and would starve the other.
"$TENSORFLOW_VENV_DIR/bin/python" - <<'PY' || die "TensorFlow CUDA verification failed. Jupyter was not started."
import sys

import tensorflow as tf

build = tf.sysconfig.get_build_info()
print(
    f"tensorflow   {tf.__version__} (built for CUDA {build.get('cuda_version')}, "
    f"cuDNN {build.get('cudnn_version')})"
)

gpus = tf.config.list_physical_devices("GPU")
if not gpus:
    sys.exit("tf.config.list_physical_devices('GPU') returned no GPUs")

for i, gpu in enumerate(gpus):
    # Take GPU memory as it is needed, not all of it, so this check also works
    # while a notebook is using the GPU.
    tf.config.experimental.set_memory_growth(gpu, True)
    name = tf.config.experimental.get_device_details(gpu).get("device_name", gpu.name)
    print(f"GPU {i}        {name}")

# Finding the GPU only shows that the CUDA libraries loaded. Run real work on
# it, including a convolution, which goes through cuDNN. With soft placement
# off, an op that cannot run on the GPU fails instead of moving to the CPU.
tf.config.set_soft_device_placement(False)
with tf.device("/GPU:0"):
    x = tf.random.uniform((1024, 1024))
    product = tf.linalg.matmul(x, x)
    conv = tf.nn.conv2d(
        tf.ones((1, 8, 8, 1)), tf.ones((3, 3, 1, 1)), strides=1, padding="VALID"
    )

for name, tensor in (("matmul", product), ("conv2d", conv)):
    if not tensor.device.endswith("GPU:0"):
        sys.exit(f"{name} ran on {tensor.device}, not on the GPU")
if not bool(tf.reduce_all(tf.math.is_finite(product))):
    sys.exit("A matrix multiply on the GPU gave a non-finite result")
if conv.shape != (1, 6, 6, 1) or not bool(tf.reduce_all(conv == 9.0)):
    sys.exit("tf.nn.conv2d gave the wrong result on the GPU")

print("CUDA is available and working.")
PY

# ---------------------------------------------------------------------------
log "Verifying that JAX can use CUDA"
# ---------------------------------------------------------------------------
"$TENSORFLOW_VENV_DIR/bin/python" - <<'PY' || die "JAX CUDA verification failed. Jupyter was not started."
import os
import sys

# Take GPU memory as it is needed, not 75% of it up front, so this check also
# works while a notebook is using the GPU.
os.environ.setdefault("XLA_PYTHON_CLIENT_PREALLOCATE", "false")

import jax
import jax.numpy as jnp

print(f"jax          {jax.__version__}")

# When its CUDA plugin cannot load, JAX only warns and computes on the CPU.
if jax.default_backend() != "gpu":
    sys.exit(f"jax.default_backend() returned {jax.default_backend()!r}, not 'gpu'")

for device in jax.devices():
    print(f"GPU {device.id}        {device.device_kind}")

# Run real work on the GPU, including a convolution, which goes through cuDNN.
x = jax.random.uniform(jax.random.key(0), (1024, 1024))
product = x @ x
conv = jax.lax.conv(
    jnp.ones((1, 1, 8, 8)), jnp.ones((1, 1, 3, 3)), window_strides=(1, 1), padding="VALID"
)

for name, array in (("matmul", product), ("conv", conv)):
    if any(device.platform != "gpu" for device in array.devices()):
        sys.exit(f"{name} ran on {array.devices()}, not on the GPU")
if not bool(jnp.all(jnp.isfinite(product))):
    sys.exit("A matrix multiply on the GPU gave a non-finite result")
if conv.shape != (1, 1, 6, 6) or not bool(jnp.all(conv == 9.0)):
    sys.exit("jax.lax.conv gave the wrong result on the GPU")

print("CUDA is available and working.")
PY

# ---------------------------------------------------------------------------
log "Starting JupyterLab for the $JUPYTER_ENV environment ($VENV_DIR) on port $JUPYTER_PORT"
# ---------------------------------------------------------------------------
jupyter="$VENV_DIR/bin/jupyter"

# Stop the server left by an earlier run of this script, if there is one. Both
# environments keep their server records in the same place, so this also stops
# a server that was started from the other environment.
"$jupyter" server stop "$JUPYTER_PORT" >/dev/null 2>&1 || true

# TensorBoard is started further down from $VENV_DIR, and only a TensorBoard
# from $VENV_DIR is stopped there. One left by a run for the other environment
# would keep port 6006, so stop it here.
pkill -f "$OTHER_VENV_DIR/bin/tensorboard" || true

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

JupyterLab is running for the $JUPYTER_ENV environment (PID $jupyter_pid, log in $JUPYTER_LOG).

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
bash "$(dirname "${BASH_SOURCE[0]}")/install_mdcat.sh"

# ---------------------------------------------------------------------------
log "ALL DONE!"
# ---------------------------------------------------------------------------
