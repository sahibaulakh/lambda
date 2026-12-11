#!/bin/bash
#
# This is from Gemini -- did not work!
#
set -e

python3 -m venv --system-site-packages ~/model-explorer-env
source ~/model-explorer-env/bin/activate

pip install ipykernel onnx onnxscript ai-edge-model-explorer

# Register this venv's Python executable with the running Jupyter server
~/model-explorer-env/bin/python -m ipykernel install \
  --user \
  --name model-explorer-env \
  --display-name "Python (Lambda Stack + ONNX)"

