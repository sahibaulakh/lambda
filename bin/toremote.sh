#!/bin/bash

set -e

log() { printf '\n==> %s\n' "$*"; }
die() { printf '\nERROR: %s\n' "$*" >&2; exit 1; }

if [[ $# -eq 0 ]]; then
    if [[ -f /tmp/last_instance_ip.txt ]]; then
        ip=$(</tmp/last_instance_ip.txt)
    else
        die "/tmp/last_instance_ip.txt not found and no IP provided."
    fi
else
    ip=$1
fi
log "Copying to ${ip}..."

folders=("bin" "models")
for folder in "${folders[@]}"; do
    rsync -ravz -e "ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null" \
        /Users/sahibaulakh/projects/lambda/remote/"${folder}"/ \
        ubuntu@${ip}:/home/ubuntu/atlasvision/"${folder}"/
done
log "Done copying to ${ip}."