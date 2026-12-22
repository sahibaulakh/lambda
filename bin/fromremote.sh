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
log "Copying from ${ip}..."

folders=("bin" "models")
for folder in "${folders[@]}"; do
    rsync -ravz -e "ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null" \
        ubuntu@${ip}:/home/ubuntu/atlasvision/"${folder}"/ \
        /Users/sahibaulakh/projects/lambda/remote/"${folder}"/
done
log "Done copying from ${ip}."