#!/bin/bash

set -e

if [[ $# -eq 0 ]]; then
    ip=$(</tmp/last_instance_ip.txt)
else
    ip=$1
fi
echo "Connecting to ${ip}..."

echo "put /Users/sahibaulakh/lambda.env /home/ubuntu/.env" | \
    sftp -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
    ubuntu@${ip}

ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
    ubuntu@${ip} \
    "bash -lc 'jupyter server list'"

ssh -t -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
    -L 7000:localhost:7000 \
    -L 8080:localhost:8080 \
    -L 6006:localhost:6006 \
    ubuntu@${ip} \
    "exec bash -l"
