#!/usr/bin/env python3
"""
List your Lambda Cloud (lambda.ai) instances.

Setup:
    pip install requests
    export LAMBDA_API_KEY="secret_..."   # create one at https://cloud.lambda.ai/api-keys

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


def print_table(instances: list[dict]) -> None:
    if not instances:
        print("No instances found.")
        return

    rows = []
    total_cents = 0
    for inst in instances:
        itype = inst.get("instance_type") or {}
        price = itype.get("price_cents_per_hour") or 0
        if inst.get("status") == "active":
            total_cents += price
        rows.append([
            inst.get("id", ""),
            inst.get("name") or "-",
            inst.get("status", ""),
            itype.get("name", ""),
            (inst.get("region") or {}).get("name", ""),
            inst.get("ip") or "-",
            f"${price / 100:.2f}/hr",
        ])

    headers = ["ID", "NAME", "STATUS", "TYPE", "REGION", "IP", "PRICE"]
    widths = [max(len(str(x)) for x in col) for col in zip(headers, *rows)]
    fmt = "  ".join(f"{{:<{w}}}" for w in widths)

    print(fmt.format(*headers))
    print(fmt.format(*["-" * w for w in widths]))
    for row in rows:
        print(fmt.format(*row))
    print(f"\n{len(instances)} instance(s). Active spend: ${total_cents / 100:.2f}/hr")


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
