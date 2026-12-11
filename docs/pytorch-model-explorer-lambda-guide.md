# Exporting PyTorch Models for Google Model Explorer (Local & Lambda Cloud `lambda-stack-24-04`)
> Author: Gemini


This document captures our complete discussion on exporting PyTorch models to disk for inspection in Google's **AI Edge Model Explorer** (`ai-edge-model-explorer`), setting up ONNX and Model Explorer on Lambda Cloud's **`lambda-stack-24-04`** base image, and connecting the custom virtual environment to Lambda's pre-running JupyterLab server.

---

## 1. Exporting a PyTorch Model for Model Explorer (General Workflow)

Google's **Model Explorer** (`ai-edge-model-explorer`) cannot load raw PyTorch `state_dict` checkpoints (`.pt` / `.pth`) because they do not store the computation graph. Instead, export your model either:

1. As a PyTorch 2 `ExportedProgram` using `torch.export` saved with a **`.pt2`** extension (recommended — preserves the `nn.Module` layer hierarchy), or
2. As an **`.onnx`** graph using `torch.onnx.export`.

### Export PyTorch Model to `.pt2`

```python
import torch
import torch.nn as nn


class ExampleModel(nn.Module):
    def __init__(self):
        super().__init__()
        self.net = nn.Sequential(
            nn.Linear(16, 32),
            nn.ReLU(),
            nn.Linear(32, 4),
        )

    def forward(self, x: torch.Tensor) -> torch.Tensor:
        return self.net(x)


def export_for_model_explorer(
    model: nn.Module,
    example_args: tuple,
    output_path: str = "model.pt2",
    example_kwargs: dict | None = None,
    dynamic_shapes: dict | tuple | None = None,
) -> None:
    model.eval()
    exported_program = torch.export.export(
        model,
        args=example_args,
        kwargs=example_kwargs,
        dynamic_shapes=dynamic_shapes,
    )
    # Must use .pt2 so Model Explorer recognizes the ExportedProgram archive
    torch.export.save(exported_program, output_path)
    print(f"Saved ExportedProgram to {output_path}")


if __name__ == "__main__":
    model = ExampleModel()
    sample_inputs = (torch.randn(8, 16),)  # Tuple of positional args to forward()

    # Optional: allow dynamic batch size instead of fixing dimension 0 to 8
    batch_dim = torch.export.Dim("batch", min=1, max=1024)
    dynamic_shapes = {"x": {0: batch_dim}}

    export_for_model_explorer(
        model,
        example_args=sample_inputs,
        output_path="model.pt2",
        dynamic_shapes=dynamic_shapes,
    )
```

### Load the Saved File Locally in Model Explorer

```bash
pip install ai-edge-model-explorer
```

* **CLI:**
  ```bash
  model-explorer model.pt2
  ```
* **Python:**
  ```python
  import model_explorer

  model_explorer.visualize("model.pt2")
  ```

### Alternative: Export to `.onnx`

```python
model.eval()
torch.onnx.export(
    model,
    sample_inputs,
    "model.onnx",
    input_names=["x"],
    output_names=["output"],
)
```

---

## 2. Adapting for Lambda Cloud (`lambda-stack-24-04` Base Image)

When running on a `lambda.com` GPU instance with the **`lambda-stack-24-04`** (Ubuntu 24.04 + Lambda Stack) base image, three environment specifics apply:

1. **PEP 668 & System PyTorch:** Lambda Stack pre-installs its hardware-matched CUDA + PyTorch build in system Python (`/usr/lib/python3/dist-packages`), while Ubuntu 24.04 blocks bare `pip install` (`error: externally-managed-environment`). Create a virtual environment with **`--system-site-packages`** so `pip` can install `onnx`, `onnxscript`, and `ai-edge-model-explorer` without hiding or overwriting Lambda's CUDA `torch`.
2. **GPU-to-CPU Portability:** Models on Lambda instances typically live on `cuda:0` (and may be wrapped in `torch.compile`, `DataParallel`, or `DistributedDataParallel`). Exporting a `.pt2` archive while tensors are on `cuda:0` embeds CUDA device metadata into the `ExportedProgram`, which fails to load on non-CUDA machines (e.g., macOS). Deep-copying to CPU before export keeps your live GPU model untouched and produces portable `.pt2` and `.onnx` files.
3. **Headless Server Viewing:** Lambda instances have no desktop browser, so Model Explorer should run with `--no_open_in_browser` over an SSH tunnel (or copy the exported files locally via `scp`).

### Environment Setup on `lambda-stack-24-04`

```bash
# Create a venv that inherits Lambda Stack's system CUDA PyTorch
python3 -m venv --system-site-packages ~/model-explorer-env
source ~/model-explorer-env/bin/activate

# Install ONNX + modern Dynamo exporter dependency + Model Explorer
# (Do NOT pass `torch` here so Lambda Stack's system build is preserved)
pip install onnx onnxscript ai-edge-model-explorer
```

### Portable GPU-Safe Export Script (`.pt2` and `.onnx`)

```python
import copy
from pathlib import Path
from typing import Any

import torch
import torch.nn as nn


def _unwrap_and_move_to_cpu(model: nn.Module) -> nn.Module:
    """Unwraps torch.compile / DDP / DataParallel and deep-copies to CPU."""
    raw = model
    if hasattr(raw, "_orig_mod"):  # torch.compile wrapper
        raw = raw._orig_mod
    if isinstance(raw, (nn.DataParallel, nn.parallel.DistributedDataParallel)):
        raw = raw.module
    return copy.deepcopy(raw).cpu().eval()


def _to_cpu(obj: Any) -> Any:
    """Recursively moves sample input tensors to CPU to match the export copy."""
    if isinstance(obj, torch.Tensor):
        return obj.detach().cpu()
    if isinstance(obj, tuple):
        return tuple(_to_cpu(v) for v in obj)
    if isinstance(obj, list):
        return [_to_cpu(v) for v in obj]
    if isinstance(obj, dict):
        return {k: _to_cpu(v) for k, v in obj.items()}
    return obj


@torch.no_grad()
def export_for_model_explorer(
    model: nn.Module,
    sample_args: tuple[Any, ...],
    output_dir: str | Path = "./exports",
    model_name: str = "model",
    sample_kwargs: dict[str, Any] | None = None,
    dynamic_shapes: dict[str, Any] | tuple[Any, ...] | None = None,
    export_pt2: bool = True,
    export_onnx: bool = True,
) -> dict[str, Path]:
    out_dir = Path(output_dir)
    out_dir.mkdir(parents=True, exist_ok=True)

    # Export on CPU so the live CUDA model stays untouched and the saved
    # .pt2/.onnx files can be opened on machines without an NVIDIA GPU.
    cpu_model = _unwrap_and_move_to_cpu(model)
    cpu_args = _to_cpu(sample_args)
    cpu_kwargs = _to_cpu(sample_kwargs) if sample_kwargs else None

    saved_files: dict[str, Path] = {}

    if export_pt2:
        pt2_path = out_dir / f"{model_name}.pt2"
        exported_program = torch.export.export(
            cpu_model,
            args=cpu_args,
            kwargs=cpu_kwargs,
            dynamic_shapes=dynamic_shapes,
        )
        torch.export.save(exported_program, pt2_path)
        saved_files["pt2"] = pt2_path
        print(f"Saved ExportedProgram (.pt2): {pt2_path}")

    if export_onnx:
        onnx_path = out_dir / f"{model_name}.onnx"
        onnx_program = torch.onnx.export(
            cpu_model,
            args=cpu_args,
            kwargs=cpu_kwargs,
            dynamo=True,  # Uses torch.export + onnxscript (PyTorch 2.5+)
            dynamic_shapes=dynamic_shapes,
        )
        onnx_program.save(str(onnx_path))
        saved_files["onnx"] = onnx_path
        print(f"Saved ONNX graph (.onnx):     {onnx_path}")

    return saved_files


if __name__ == "__main__":
    device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
    print(f"Running on device: {device} (PyTorch {torch.__version__})")

    class ExampleMLP(nn.Module):
        def __init__(self) -> None:
            super().__init__()
            self.net = nn.Sequential(
                nn.Linear(16, 64),
                nn.GELU(),
                nn.Linear(64, 4),
            )

        def forward(self, x: torch.Tensor) -> torch.Tensor:
            return self.net(x)

    # Simulate a GPU-resident model on a Lambda instance
    gpu_model = ExampleMLP().to(device)
    gpu_inputs = (torch.randn(8, 16, device=device),)

    batch_dim = torch.export.Dim("batch", min=1, max=1024)

    export_for_model_explorer(
        model=gpu_model,
        sample_args=gpu_inputs,
        output_dir="./exports",
        model_name="example_mlp",
        dynamic_shapes={"x": {0: batch_dim}},
    )
```

### Viewing the Exported Model from Lambda Cloud

#### Option A: Run Model Explorer on the Lambda instance via SSH port forwarding

1. On the Lambda instance (with `~/model-explorer-env` activated):
   ```bash
   model-explorer ./exports/example_mlp.pt2 ./exports/example_mlp.onnx \
     --host 127.0.0.1 \
     --port 8080 \
     --no_open_in_browser
   ```
   *(Or from Python/Jupyter: `model_explorer.visualize("./exports/example_mlp.pt2", host="127.0.0.1", port=8080, no_open_in_browser=True)`)*
2. From your local machine, forward port `8080` and open `http://localhost:8080`:
   ```bash
   ssh -N -L 8080:127.0.0.1:8080 ubuntu@<LAMBDA_INSTANCE_IP>
   ```

#### Option B: Copy the exported files to your local machine

Because the script exports on CPU, you can `scp` either file to your Mac/laptop and open it locally without CUDA:

```bash
scp ubuntu@<LAMBDA_INSTANCE_IP>:~/exports/example_mlp.pt2 ./
model-explorer ./example_mlp.pt2
```

---

## 3. Using the Virtual Environment in Lambda's Pre-Running Jupyter Server

**Do I need to restart Lambda's Jupyter server inside the new environment?**

**No** — you do not need to restart the Jupyter server (and you should leave Lambda's managed Cloud IDE service running as-is, since Lambda manages its authentication and proxy).

Jupyter separates the **JupyterLab web server** from **kernels** (the Python processes executing notebook cells). The already-running Jupyter server automatically discovers new user kernels registered under `~/.local/share/jupyter/kernels/`.

### Step-by-Step Instructions

1. **Open a Terminal** (either via SSH or via **File → New → Terminal** directly inside Lambda's running JupyterLab).
2. **Create the venv, install dependencies, and register the kernel:**
   ```bash
   python3 -m venv --system-site-packages ~/model-explorer-env
   source ~/model-explorer-env/bin/activate

   pip install ipykernel onnx onnxscript ai-edge-model-explorer

   # Register this venv's Python executable with the running Jupyter server
   ~/model-explorer-env/bin/python -m ipykernel install \
     --user \
     --name model-explorer-env \
     --display-name "Python (Lambda Stack + ONNX)"
   ```
3. **Switch your notebook to the new kernel:**
   * Refresh your JupyterLab browser tab so the UI reloads the kernel list.
   * **New notebook:** Click **Python (Lambda Stack + ONNX)** on the Launcher tab.
   * **Existing notebook:** Click the kernel name in the **top-right corner** (e.g., `Python 3 (ipykernel)`) — or go to **Kernel → Change Kernel…** — and choose **Python (Lambda Stack + ONNX)**.
4. **Verify in a notebook cell:**
   ```python
   import sys, torch, onnx
   print("Python:", sys.executable)
   print("PyTorch:", torch.__version__, "| CUDA available:", torch.cuda.is_available())
   print("ONNX:", onnx.__version__)
   ```
   `sys.executable` should point to `/home/ubuntu/model-explorer-env/bin/python`, `torch.cuda.is_available()` should return `True`, and `onnx` will import cleanly.
