#!/bin/bash

set -e

if [[ $# -eq 0 ]]; then
    echo "IP address required."
    exit 1
fi

echo "put /Users/sahibaulakh/lambda.env /home/ubuntu/.env" | \
    sftp -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
    ubuntu@${1}

ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
    ubuntu@${1} \
    "bash -lc 'jupyter server list'"

ssh -t -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
    -L 7000:localhost:7000 \
    -L 8080:localhost:8080 \
    -L 6006:localhost:6006 \
    ubuntu@${1} \
    "exec bash -l"
