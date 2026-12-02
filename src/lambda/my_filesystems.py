#!/usr/bin/env python3
"""
List the persistent file systems in your Lambda Cloud (lambda.ai) account.

Setup:
    LAMBDA_API_KEY must be set in ~/.env (or the environment).

Usage:
    python my_filesystems.py
"""

import os
import sys

import requests
from dotenv import load_dotenv

API_URL = "https://cloud.lambda.ai/api/v1/file-systems"


def fetch_filesystems(api_key: str) -> list[dict]:
    resp = requests.get(
        API_URL,
        headers={"Authorization": f"Bearer {api_key}", "Accept": "application/json"},
        timeout=30,
    )
    if resp.status_code != 200:
        try:
            err = resp.json().get("error", {})
            msg = f"{err.get('code', '')}: {err.get('message', resp.text)}"
        except ValueError:
            msg = resp.text
        raise RuntimeError(f"Lambda API returned HTTP {resp.status_code} - {msg}")
    return resp.json().get("data", [])


def human_bytes(n) -> str:
    if n is None:
        return "-"
    size = float(n)
    for unit in ("B", "KiB", "MiB", "GiB", "TiB"):
        if size < 1024 or unit == "TiB":
            return f"{size:.0f} {unit}" if unit == "B" else f"{size:.1f} {unit}"
        size /= 1024


def print_report(filesystems: list[dict]) -> None:
    if not filesystems:
        print("No file systems found.")
        return

    filesystems = sorted(
        filesystems,
        key=lambda fs: ((fs.get("region") or {}).get("name", ""), fs.get("name", "")),
    )

    headers = ["NAME", "ID", "REGION", "MOUNT POINT", "USED", "IN USE", "CREATED"]
    table = []
    for fs in filesystems:
        table.append([
            fs.get("name", ""),
            fs.get("id", ""),
            (fs.get("region") or {}).get("name", ""),
            fs.get("mount_point", ""),
            human_bytes(fs.get("bytes_used")),
            "yes" if fs.get("is_in_use") else "no",
            (fs.get("created") or "")[:19].replace("T", " "),
        ])

    widths = [max(len(str(x)) for x in col) for col in zip(headers, *table)]
    fmt = "  ".join(f"{{:<{w}}}" for w in widths)

    print(fmt.format(*headers))
    print(fmt.format(*["-" * w for w in widths]))
    for row in table:
        print(fmt.format(*row))

    n_regions = len({row[2] for row in table})
    print(f"\n{len(table)} file system(s) across {n_regions} region(s).")


def main() -> None:
    load_dotenv(os.path.expanduser("~/.env"))
    api_key = os.environ.get("LAMBDA_API_KEY")
    if not api_key:
        sys.exit("LAMBDA_API_KEY not found in ~/.env or the environment.")

    try:
        filesystems = fetch_filesystems(api_key)
    except (requests.RequestException, RuntimeError) as e:
        sys.exit(f"Error: {e}")

    print_report(filesystems)


if __name__ == "__main__":
    main()
