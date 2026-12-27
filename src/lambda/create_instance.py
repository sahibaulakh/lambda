#!/usr/bin/env -S uv run --project /Users/sahibaulakh/projects/lambda

"""
Launch a new instance on Lambda Cloud (lambda.ai).

By default it attaches the file system named "atlasvision" in the chosen
region, uses the SSH key "Mac", and does not create or attach a firewall
ruleset.

Setup:
    LAMBDA_API_KEY must be set in ~/.env (or the environment).

Usage:
    python create_instance.py                       # all defaults
    python create_instance.py --dry-run             # show the request, launch nothing
    python create_instance.py -t gpu_1x_a100 -r us-east-1 --wait
    python create_instance.py --no-filesystem
"""

import argparse
from logging import log
import os
import subprocess
import sys
import time
from pathlib import Path

import requests
from dotenv import load_dotenv
from rich.console import Console
from rich.markup import escape
from rich.progress import BarColumn, Progress, TextColumn
from rich.table import Table
import datetime

BASE_URL = "https://cloud.lambda.ai/api/v1"

DEFAULT_INSTANCE_TYPE = "gpu_1x_a10"
DEFAULT_REGION = "us-east-1"
DEFAULT_IMAGE = "GPU Base 24.04"
DEFAULT_SSH_KEY = "Mac"
FILESYSTEM_NAME = "atlasvision"
READY_SONG = Path(__file__).resolve().parent / "beethoven5.mp3"

SETUP_SCRIPT = "/home/ubuntu/atlasvision/bin/setup_env.sh"
SETUP_STDOUT = "/tmp/setup.out"
SETUP_STDERR = "/tmp/setup.err"

def notify(title, text):
    """Notification to MacOS. Uses AppleScript to display a notification."""
    subprocess.run(["osascript", "-e", f'display notification "{text}" with title "{title}"'])


def play_song(path, seconds=30):
    """Play the first `seconds` of an audio file in the background (macOS)."""
    subprocess.Popen(
        ["afplay", "-t", str(seconds), str(path)],
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )


def timeToStr(startTime, endTime):
    elapsed_seconds = (endTime - startTime).total_seconds()
    minutes, seconds = divmod(int(elapsed_seconds), 60)
    hours, minutes = divmod(minutes, 60)

    match (hours, minutes, seconds):
        case (0, 0, seconds):
            return f"{seconds}s"
        case (0, minutes, seconds):
            return f"{minutes}m {seconds}s"
        case (hours, minutes, seconds):
            return f"{hours}h {minutes}m {seconds}s"

        
def api(method: str, path: str, api_key: str, **kwargs):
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
            if err.get("suggestion"):
                msg += f" ({err['suggestion']})"
        except ValueError:
            msg = resp.text
        raise RuntimeError(f"HTTP {resp.status_code} on {path} - {msg}")
    return resp.json().get("data", {})


def resolve_image_family(api_key: str, image_name: str, region: str) -> str:
    """Map an image display name (e.g. "Lambda Stack 24.04") to its family id.

    Launching by family lets Lambda pick the right build (x86_64 / arm64)
    for the instance type.
    """
    images = api("GET", "/images", api_key)
    in_region = [i for i in images if (i.get("region") or {}).get("name") == region]
    for img in in_region:
        if img.get("name") == image_name or img.get("family") == image_name:
            return img["family"]
    names = sorted({i.get("name", "") for i in in_region})
    raise RuntimeError(
        f"Image '{image_name}' not found in {region}. Available: {', '.join(names) or 'none'}"
    )


def resolve_filesystem(api_key: str, region: str) -> str:
    """Find the file system in `region` named FILESYSTEM_NAME"""
    filesystems = api("GET", "/file-systems", api_key)
    matches = [
        fs["name"]
        for fs in filesystems
        if fs.get("name", "") == FILESYSTEM_NAME
        and (fs.get("region") or {}).get("name") == region
    ]
    if not matches:
        raise RuntimeError(
            f"No file system named '{FILESYSTEM_NAME}' in {region}. "
            "Use --filesystem NAME or --no-filesystem."
        )
    if len(matches) > 1:
        raise RuntimeError(
            f"More than one file system matches: {', '.join(matches)}. Use --filesystem NAME."
        )
    return matches[0]


def wait_until_active(api_key: str, instance_id: str, timeout_s: int = 1200) -> dict:
    start = time.monotonic()
    progress = Progress(
        TextColumn("  status: [bold]{task.fields[status]}[/bold]"),
        BarColumn(),
        TextColumn("{task.completed:.0f}/{task.total:.0f}s"),
    )
    with progress:
        task = progress.add_task("wait", total=timeout_s, status="...")
        while True:
            inst = api("GET", f"/instances/{instance_id}", api_key)
            status = inst.get("status")
            elapsed = time.monotonic() - start
            progress.update(task, completed=min(elapsed, timeout_s), status=status)
            if status == "active" and inst.get("ip"):
                return inst
            if status in ("terminated", "terminating", "unhealthy"):
                raise RuntimeError(f"Instance {instance_id} entered status '{status}'.")
            if elapsed > timeout_s:
                raise RuntimeError(f"Timed out after {timeout_s}s waiting for {instance_id}.")
            time.sleep(15)


def main() -> None:
    parser = argparse.ArgumentParser(description="Launch a Lambda Cloud instance.")
    parser.add_argument("-t", "--instance-type", default=DEFAULT_INSTANCE_TYPE,
                        help=f"Instance type (default: {DEFAULT_INSTANCE_TYPE})")
    parser.add_argument("-r", "--region", default=DEFAULT_REGION,
                        help=f"Region (default: {DEFAULT_REGION})")
    parser.add_argument("-i", "--image", default=DEFAULT_IMAGE,
                        help=f"Base image name or family (default: '{DEFAULT_IMAGE}')")
    parser.add_argument("-k", "--ssh-key", default=DEFAULT_SSH_KEY,
                        help=f"SSH key name (default: {DEFAULT_SSH_KEY})")
    parser.add_argument("-n", "--name", default=None, help="Instance name (optional)")
    parser.add_argument("-e", "--env", default=None, help="Environment name")
    fs = parser.add_mutually_exclusive_group()
    fs.add_argument("-f", "--filesystem", default=FILESYSTEM_NAME,
                    help=f"File system to attach (default: {FILESYSTEM_NAME})")
    fs.add_argument("--no-filesystem", action="store_true", help="Do not attach a file system")
    parser.add_argument("--nowait", action="store_true",
                        help="Do not wait until the instance is active.")
    parser.add_argument("--dry-run", action="store_true",
                        help="Print the launch request without launching")
    args = parser.parse_args()

    # Assign name if not provided
    if not args.name:
        args.name = f"av_{args.instance_type}"

    # Check environment name
    if not args.env:
        sys.exit("""Environment name is required and must be "pytorch" or "tensorflow".""")
    if args.env != "pytorch" and args.env != "tensorflow":
        sys.exit("Invalid environment name specified.")
    # cloud-init runs this once, as root, on the instance's first boot. The setup
    # script refuses to run as root and installs into $HOME, so it is run as the
    # "ubuntu" user with that user's HOME.
    USER_DATA = f"""#cloud-config
    runcmd:
    - sudo -u ubuntu -H bash {SETUP_SCRIPT} {args.env} >{SETUP_STDOUT} 2>{SETUP_STDERR}
    """

    # python-dotenv does not expand "~", so expand it explicitly.
    load_dotenv(os.path.expanduser("~/.env"))
    api_key = os.getenv("LAMBDA_API_KEY")
    if not api_key:
        sys.exit("LAMBDA_API_KEY not found in ~/.env or the environment.")

    try:
        family = resolve_image_family(api_key, args.image, args.region)
        if args.no_filesystem:
            filesystem = None
        else:
            filesystem = args.filesystem or resolve_filesystem(api_key, args.region)
    except (requests.RequestException, RuntimeError) as e:
        sys.exit(f"Error: {e}")

    # No "firewall_rulesets" key: no ruleset is created or attached.
    payload = {
        "region_name": args.region,
        "instance_type_name": args.instance_type,
        "ssh_key_names": [args.ssh_key],
        "image": {"family": family},
        "user_data": USER_DATA,
    }
    if filesystem:
        payload["file_system_names"] = [filesystem]
    if args.name:
        payload["name"] = args.name

    table = Table(title="Launch request", show_header=False, title_justify="left")
    table.add_column("Field", style="bold cyan", no_wrap=True)
    table.add_column("Value", overflow="fold")
    table.add_row("Instance type", escape(args.instance_type))
    table.add_row("Region", f"[bold magenta]{escape(args.region)}[/bold magenta]")
    table.add_row("Image", f"{escape(args.image)} [dim](family: {escape(family)})[/dim]")
    table.add_row("SSH key", escape(args.ssh_key))
    table.add_row("File system", escape(filesystem) if filesystem else "[dim]-[/dim]")
    table.add_row("Name", escape(args.name) if args.name else "[dim]-[/dim]")
    table.add_row("User data", escape(USER_DATA.strip()))
    Console().print(table)
    launched_at = datetime.datetime.today()

    if args.dry_run:
        print("\nDry run - nothing launched.")
        return

    try:
        result = api("POST", "/instance-operations/launch", api_key, json=payload)
    except (requests.RequestException, RuntimeError) as e:
        sys.exit(f"Error launching instance: {e}")

    ids = result.get("instance_ids", [])
    print(f"\nLaunched {len(ids)} instance(s): {', '.join(ids)}")

    if not args.nowait:
        for instance_id in ids:
            print(f"\nWaiting for {instance_id} ...")
            try:
                inst = wait_until_active(api_key, instance_id)
            except (requests.RequestException, RuntimeError) as e:
                sys.exit(f"Error: {e}")
            msg = f"Took {timeToStr(launched_at, datetime.datetime.today())} to launch."
            notify("Instance ready", msg)
            print(msg)
            print(f"Ready: ssh ubuntu@{inst['ip']}")
            with open("/tmp/last_instance_ip.txt", "w") as f:
                f.write(inst["ip"] + "\n")
        play_song(READY_SONG)

if __name__ == "__main__":
    main()
