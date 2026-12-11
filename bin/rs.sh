#!/bin/bash
#
# TODO:
# 1. Make the file system name the second parameter to override the default value of "av-us-south-2".
# 2. Similar script for moving things in the other direction (from local to remote).
#
set -e

if [[ $# -eq 0 ]]; then
    echo "IP address required."
    exit 1
fi

rsync -ravz -e "ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null" \
    ubuntu@${1}:/home/ubuntu/av-us-south-2/ \
    /Users/sahibaulakh/projects/lambda/remote

