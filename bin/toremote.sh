#!/bin/bash
#
# TODO:
# 1. Make the file system name the second parameter to override the default value of "av-us-south-2".
#
set -e

if [[ $# -eq 0 ]]; then
    echo "IP address required."
    exit 1
fi

rsync -ravz -e "ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null" \
    /Users/sahibaulakh/projects/lambda/remote \
    ubuntu@${1}:/home/ubuntu/av-us-south-2/

