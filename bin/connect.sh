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
log "Connecting to ${ip}..."

# Copy the local ~/lambda.env file to the remote ~/.env file.
#
# This file should have WANDB_API_KEY and HF_TOKEN in it.
echo "put /Users/sahibaulakh/lambda.env /home/ubuntu/.env" | \
    sftp -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
    ubuntu@${ip}

export JUPYTER_PORT=8888
export MODEL_EXPLORER_PORT=8080
export TENSORBOARD_PORT=6006

if lsof -nP -iTCP:${JUPYTER_PORT} -sTCP:LISTEN >/dev/null; then
    log "Port ${JUPYTER_PORT} is in use, skipping port forwardning..."

    ssh -t -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
        ubuntu@${ip} \
        "exec bash -l"
else
    log "Port ${JUPYTER_PORT} is free, forwarding ports..."

    ssh -t -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
        -L ${JUPYTER_PORT}:localhost:${JUPYTER_PORT} \
        -L ${MODEL_EXPLORER_PORT}:localhost:${MODEL_EXPLORER_PORT} \
        -L ${TENSORBOARD_PORT}:localhost:${TENSORBOARD_PORT} \
        ubuntu@${ip} \
        "exec bash -l"
fi