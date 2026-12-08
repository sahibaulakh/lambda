#!/usr/bin/env -S uv run --project /Users/sahibaulakh/projects/lambda

"""
List your Lambda Cloud (lambda.ai) instances.

Setup:
    LAMBDA_API_KEY must be set in ~/.env (or the environment).

Usage:
    python lambda_instances.py               # all instances
    python lambda_instances.py --status active
    python lambda_instances.py --json        # raw JSON output
"""

import argparse
import json
import os
import sys

import requests
from dotenv import load_dotenv
from rich.console import Console
from rich.markup import escape
from rich.table import Table

API_URL = "https://cloud.lambda.ai/api/v1/instances"


def list_instances(api_key: str) -> list[dict]:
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


STATUS_STYLES = {
    "active": "green",
    "booting": "yellow",
    "unhealthy": "bold red",
    "terminating": "red",
    "terminated": "dim",
}


def print_table(instances: list[dict]) -> None:
    console = Console()
    if not instances:
        console.print("[yellow]No instances found.[/yellow]")
        return

    total_cents = sum(
        (inst.get("instance_type") or {}).get("price_cents_per_hour") or 0
        for inst in instances
        if inst.get("status") == "active"
    )

    table = Table(
        title="Lambda Cloud instances",
        caption=f"{len(instances)} instance(s). Active spend: ${total_cents / 100:.2f}/hr",
        header_style="bold cyan",
        row_styles=["", "dim"],
    )
    table.add_column("ID", overflow="fold")
    table.add_column("Status", no_wrap=True)
    table.add_column("Type", no_wrap=True)
    table.add_column("Region", style="bold magenta", no_wrap=True)
    table.add_column("IP", no_wrap=True)
    table.add_column("Price", justify="right", style="green", no_wrap=True)

    for inst in instances:
        itype = inst.get("instance_type") or {}
        price = itype.get("price_cents_per_hour") or 0
        status = str(inst.get("status", ""))
        style = STATUS_STYLES.get(status, "")
        table.add_row(
            escape(str(inst.get("id", ""))),
            f"[{style}]{escape(status)}[/{style}]" if style else escape(status),
            escape(str(itype.get("name", ""))),
            escape(str((inst.get("region") or {}).get("name", ""))),
            escape(str(inst.get("ip") or "-")),
            f"${price / 100:.2f}/hr",
        )

    console.print(table)


def main() -> None:
    parser = argparse.ArgumentParser(description="List Lambda Cloud instances.")
    parser.add_argument("--status", help="Filter by status (active, booting, unhealthy, terminating)")
    parser.add_argument("--json", action="store_true", help="Print raw JSON")
    args = parser.parse_args()

    load_dotenv(os.path.expanduser("~/.env"))
    api_key = os.environ.get("LAMBDA_API_KEY")
    
    if not api_key:
        sys.exit("Set the LAMBDA_API_KEY environment variable first.")

    try:
        instances = list_instances(api_key)
    except (requests.RequestException, RuntimeError) as e:
        sys.exit(f"Error: {e}")

    if args.status:
        instances = [i for i in instances if i.get("status") == args.status]

    if args.json:
        print(json.dumps(instances, indent=2))
    else:
        print_table(instances)


if __name__ == "__main__":
    main()
