
#!/bin/bash

set -e

ssh -o StrictHostKeyChecking=accept-new \
    -t -L 7000:127.0.0.1:7000 ubuntu@${1} \
    "bash -lic 'jupyter server list'; bash -l"
