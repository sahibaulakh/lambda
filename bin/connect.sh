
#!/bin/bash

set -e

echo "put /Users/sahibaulakh/wandb.env /home/ubuntu/.env" | \
    sftp -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
    ubuntu@${1}

# TODO: Run "bash -lic 'jupyter server list'" after connecting.
ssh -t -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
    -L 7000:localhost:7000 \
    ubuntu@${1} \
    "exec bash -l"
