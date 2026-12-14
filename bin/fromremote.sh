#!/bin/bash

set -e

if [[ $# -eq 0 ]]; then
    ip=$(</tmp/last_instance_ip.txt)
else
    ip=$1
fi
echo "Copying from ${ip}..."

folders=("bin" "models")
for folder in "${folders[@]}"; do
    rsync -ravz -e "ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null" \
        ubuntu@${ip}:/home/ubuntu/atlasvision/"${folder}"/ \
        /Users/sahibaulakh/projects/lambda/remote/"${folder}"/
done
