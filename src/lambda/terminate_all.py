#!/usr/bin/env -S uv run --project /Users/sahibaulakh/projects/lambda

"""
Terminate ALL active instances on Lambda Cloud (lambda.ai).

WARNING: Termination is permanent. Data on the instances' local disks is lost
(persistent filesystems are not deleted).

Setup:
    pip install requests python-dotenv
    # ~/.env must contain:
    #   LAMBDA_API_KEY=secret_...

Usage:
    python lambda_terminate_all.py --dry-run   # show what would be terminated
    python lambda_terminate_all.py             # asks for confirmation
    python lambda_terminate_all.py --yes       # no prompt (for scripts/cron)
"""

import argparse
import os
import sys

import requests
from dotenv import load_dotenv

BASE_URL = "https://cloud.lambda.ai/api/v1"


def api(method: str, path: str, api_key: str, **kwargs) -> dict:
    resp = requests.request(
        method,
        f"{BASE_URL}{path}",
        headers={"Authorization": f"Bearer {api_key}", "Accept": "application/json"},
        timeout=60,
        **kwargs,
    )
    if resp.status_code != 200:
        try:
            err = resp.json().get("error", {})
            msg = f"{err.get('code', '')}: {err.get('message', resp.text)}"
        except ValueError:
            msg = resp.text
        raise RuntimeError(f"HTTP {resp.status_code} on {path} - {msg}")
    return resp.json().get("data", {})


def describe(inst: dict) -> str:
    itype = (inst.get("instance_type") or {}).get("name", "?")
    region = (inst.get("region") or {}).get("name", "?")
    return f"{inst['id']}  {inst.get('name') or '-'}  {itype}  {region}  {inst.get('ip') or '-'}"


def main() -> None:
    parser = argparse.ArgumentParser(description="Terminate all active Lambda Cloud instances.")
    parser.add_argument("--dry-run", action="store_true", help="List targets without terminating")
    parser.add_argument("--yes", "-y", action="store_true", help="Skip the confirmation prompt")
    args = parser.parse_args()

    # python-dotenv does not expand "~", so expand it explicitly.
    load_dotenv(os.path.expanduser("~/.env"))
    api_key = os.getenv("LAMBDA_API_KEY")
    if not api_key:
        sys.exit("LAMBDA_API_KEY not found in ~/.env or the environment.")

    try:
        instances = api("GET", "/instances", api_key)
    except (requests.RequestException, RuntimeError) as e:
        sys.exit(f"Error listing instances: {e}")

    active = [i for i in instances if i.get("status") == "active"]
    if not active:
        print("No active instances. Nothing to do.")
        return

    print(f"Found {len(active)} active instance(s):")
    for inst in active:
        print("  " + describe(inst))

    if args.dry_run:
        print("\nDry run - nothing terminated.")
        return

    if not args.yes:
        answer = input(f"\nPermanently terminate these {len(active)} instance(s)? Type 'yes' to confirm: ")
        if answer.strip().lower() != "yes":
            print("Aborted.")
            return

    try:
        result = api(
            "POST",
            "/instance-operations/terminate",
            api_key,
            json={"instance_ids": [i["id"] for i in active]},
        )
    except (requests.RequestException, RuntimeError) as e:
        sys.exit(f"Error terminating instances: {e}")

    terminated = result.get("terminated_instances", [])
    print(f"\nTerminated {len(terminated)} instance(s):")
    for inst in terminated:
        print(f"  {inst['id']}  -> {inst.get('status', 'terminating')}")


if __name__ == "__main__":
    main()
