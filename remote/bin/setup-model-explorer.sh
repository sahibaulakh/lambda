#!/usr/bin/env bash
# One-time setup for Model Explorer on a Lambda Cloud instance (Lambda Stack 24.04 image).
#
# Ubuntu 24.04 blocks system-wide "pip install" (PEP 668), and pip-installing TensorFlow
# would shadow Lambda Stack's CUDA build. So this makes a venv that can still see Lambda
# Stack's packages (--system-site-packages, as Lambda's docs recommend) and installs only
# Model Explorer into it.
#
# Usage: bash setup_model_explorer_lambda.sh [venv-path]   (default: ~/model-explorer-venv)
#
set -euo pipefail

VENV="${1:-$HOME/model-explorer-venv}"

if [ ! -x "$VENV/bin/python" ]; then
  if ! python3 -m venv --system-site-packages "$VENV" 2>/dev/null; then
    echo "python3-venv is missing; installing it."
    sudo apt-get update -qq && sudo apt-get install -y -qq python3-venv
    python3 -m venv --system-site-packages "$VENV"
  fi
fi

# Installs Model Explorer and its small dependencies (Flask etc.). It does not pull in
# TensorFlow or PyTorch, and pip leaves already-satisfied system packages alone.
"$VENV/bin/pip" install --quiet --upgrade pip
"$VENV/bin/pip" install python-dotenv
"$VENV/bin/pip" install torch==2.15.0 torchvision torchaudio 
"$VENV/bin/pip" install --quiet --upgrade "numpy<2" ipykernel onnx onnxscript ai-edge-model-explorer

"$VENV/bin/python" - "$VENV" <<'EOF'
import os, sys
os.environ["TF_CPP_MIN_LOG_LEVEL"] = "3"
os.environ["KERAS_BACKEND"] = "tensorflow"
venv = os.path.realpath(sys.argv[1])
import tensorflow as tf, keras, model_explorer  # noqa: F401
print(f"TensorFlow {tf.__version__}  ({os.path.dirname(tf.__file__)})")
print(f"Keras      {keras.__version__}")
print("Model Explorer imported OK")
if os.path.realpath(tf.__file__).startswith(venv):
    print("WARNING: TensorFlow was installed inside the venv and hides Lambda Stack's GPU build.\n"
          f"         Remove it with: {venv}/bin/pip uninstall tensorflow")
EOF

# Register this venv's Python executable with the running Jupyter server
${VENV}/bin/python -m ipykernel install \
  --user \
  --name model-explorer-venv \
  --display-name "Python 2.15 (Lambda Stack + ONNX)"
