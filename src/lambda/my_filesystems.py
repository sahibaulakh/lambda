#!/usr/bin/env -S uv run --project /Users/sahibaulakh/projects/lambda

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
from rich.console import Console
from rich.markup import escape
from rich.table import Table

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
    console = Console()
    if not filesystems:
        console.print("[yellow]No file systems found.[/yellow]")
        return

    def region_of(fs: dict) -> str:
        return (fs.get("region") or {}).get("name", "")

    filesystems = sorted(filesystems, key=lambda fs: (region_of(fs), fs.get("name", "")))
    n_regions = len({region_of(fs) for fs in filesystems})

    table = Table(
        title="Lambda Cloud file systems",
        caption=f"{len(filesystems)} file system(s) across {n_regions} region(s)",
        header_style="bold cyan",
        row_styles=["", "dim"],
    )
    table.add_column("Name", style="bold", overflow="fold")
    table.add_column("Region", style="bold magenta", no_wrap=True)
    table.add_column("Mount point", overflow="fold")
    table.add_column("Used", justify="right", no_wrap=True)
    table.add_column("In use", justify="center", no_wrap=True)

    for fs in filesystems:
        table.add_row(
            escape(str(fs.get("name", ""))),
            escape(region_of(fs)),
            escape(str(fs.get("mount_point", ""))),
            human_bytes(fs.get("bytes_used")),
            "[green]yes[/green]" if fs.get("is_in_use") else "[dim]no[/dim]",
        )

    console.print(table)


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
