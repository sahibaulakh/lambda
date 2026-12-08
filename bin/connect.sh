
#!/bin/bash

set -e

echo "put /Users/sahibaulakh/wandb.env /home/ubuntu/.env" | \
    sftp -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
    ubuntu@${1}

ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null ubuntu@${1} "bash -lc 'jupyter server list'"

ssh -t -L 7000:localhost:7000 ubuntu@${1} "exec bash -l"