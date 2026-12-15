#!/usr/bin/env -S uv run --project /Users/sahibaulakh/projects/lambda

"""
List Lambda Cloud (lambda.ai) instance types that currently have capacity,
filtered by a maximum price per hour.

Setup:
    LAMBDA_API_KEY must be set in ~/.env (or the environment).

Usage:
    python available_instances.py            # instances <= $2.00/hr
    python available_instances.py 5          # instances <= $5.00/hr
"""

import argparse
import os
import sys
from itertools import groupby

import requests
from dotenv import load_dotenv
from rich.console import Console
from rich.markup import escape
from rich.table import Table

API_URL = "https://cloud.lambda.ai/api/v1/instance-types"

def fetch_instance_types(api_key: str) -> dict:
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
    return resp.json().get("data", {})


def available_rows(data: dict, max_price: float) -> list[dict]:
    """One row per (instance type, region) with capacity, at or under max_price."""
    max_cents = round(max_price * 100)
    rows = []
    for entry in data.values():
        itype = entry.get("instance_type") or {}
        price = itype.get("price_cents_per_hour") or 0
        if price > max_cents:
            continue
        specs = itype.get("specs") or {}
        for region in entry.get("regions_with_capacity_available") or []:
            rows.append({
                "instance": itype.get("name", ""),
                "gpu": itype.get("gpu_description") or itype.get("description", ""),
                "gpus": specs.get("gpus", ""),
                "vcpus": specs.get("vcpus", ""),
                "memory_gib": specs.get("memory_gib", ""),
                "region": region.get("name", ""),
                "region_desc": region.get("description", ""),
                "price_cents": price,
            })
    rows.sort(key=lambda r: (r["region"], r["price_cents"], r["instance"]))
    return rows


def print_report(rows: list[dict], max_price: float) -> None:
    console = Console()
    if not rows:
        console.print(
            f"[yellow]No instances with available capacity at or under "
            f"${max_price:.2f}/hr.[/yellow]"
        )
        return

    n_types = len({r["instance"] for r in rows})
    table = Table(
        title=f"Lambda Cloud instances available at or under ${max_price:.2f}/hr",
        caption=f"{n_types} instance type(s) across {len(rows)} region slot(s)",
        header_style="bold cyan",
        row_styles=["", "dim"],
    )
    table.add_column("Region", style="bold magenta")
    table.add_column("Instance", style="bold", overflow="fold")
    table.add_column("GPU", min_width=10)
    table.add_column("GPUs", justify="right", no_wrap=True)
    table.add_column("vCPUs", justify="right", no_wrap=True)
    table.add_column("RAM (GiB)", justify="right", no_wrap=True)
    table.add_column("Price/hr", justify="right", style="green", no_wrap=True)

    # Rows are already sorted by region, so groupby yields one group per region.
    # The region label appears only on its first row, with a rule between regions.
    for i, ((region, region_desc), group) in enumerate(
        groupby(rows, key=lambda r: (r["region"], r["region_desc"]))
    ):
        if i:
            table.add_section()
        label = escape(region)
        if region_desc:
            label += f"\n[dim]{escape(region_desc)}[/dim]"
        for j, r in enumerate(group):
            table.add_row(
                label if j == 0 else "",
                escape(str(r["instance"])),
                escape(str(r["gpu"])),
                str(r["gpus"]),
                str(r["vcpus"]),
                str(r["memory_gib"]),
                f"${r['price_cents'] / 100:.2f}",
            )

    console.print(table)


def main() -> None:
    parser = argparse.ArgumentParser(
        description="List available Lambda Cloud instances under a max hourly price."
    )
    parser.add_argument(
        "max_price", nargs="?", type=float, default=20.0,
        help="Maximum price in USD per hour (default: 20.00)",
    )
    args = parser.parse_args()

    load_dotenv(os.path.expanduser("~/.env"))
    api_key = os.environ.get("LAMBDA_API_KEY")
    if not api_key:
        sys.exit("LAMBDA_API_KEY not found in ~/.env or the environment.")

    try:
        data = fetch_instance_types(api_key)
    except (requests.RequestException, RuntimeError) as e:
        sys.exit(f"Error: {e}")

    print_report(available_rows(data, args.max_price), args.max_price)


if __name__ == "__main__":
    main()
