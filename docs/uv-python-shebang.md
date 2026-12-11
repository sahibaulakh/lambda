# Shebang lines for Python scripts that run under uv

It depends on what "a specific uv environment" means for you. There are three common cases.

## 1. A self-contained script that declares its own dependencies (usually the best choice)

```python
#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.12"
# dependencies = [
#     "requests",
#     "pandas",
# ]
# ///

import requests
...
```

uv reads the inline metadata block (PEP 723) and builds a cached environment with exactly those dependencies. You don't need a project or a `.venv`. To add a dependency, run `uv add --script myscript.py requests`. To pin versions, run `uv lock --script myscript.py`.

## 2. A script that should run inside an existing uv project's environment

```python
#!/usr/bin/env -S uv run --project /absolute/path/to/project
```

This uses that project's `pyproject.toml` and lockfile, and syncs the `.venv` if it's out of date. Because `--project` doesn't change your working directory, relative paths in the script still resolve from where you run it.

## 3. Calling the venv's interpreter directly (fastest, no uv involved)

```python
#!/absolute/path/to/project/.venv/bin/python
```

This skips uv's sync check, so it starts a little faster. The downside is that it breaks if the `.venv` is deleted or moved, and it won't pick up dependency changes until you run `uv sync`.

## Notes

- You need the `-S` in `env -S` to pass more than one argument on a shebang line. macOS supports it, and so does Linux with coreutils 8.30 or later.
- Add `--quiet` (for example, `uv run --quiet --script`) to hide uv's "Installed N packages" output.
- Make the file executable with `chmod +x myscript.py`.

## Recommendation

Use option 1 for standalone scripts and option 2 for scripts that belong to a project.
