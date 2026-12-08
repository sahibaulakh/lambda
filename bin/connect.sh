
#!/bin/bash

set -e

#ssh -t \
#    -L 7000:127.0.0.1:7000 \
#    ubuntu@${1} \
#    "bash -lic 'jupyter server list'; exec bash -l"

ssh -t -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
    -L 7000:localhost:7000 \
    ubuntu@${1} \
    "exec bash -l"

# ssh -t -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null 
# -L 7000:localhost:7000 -L 6006:localhost:6006 user@remote-server-ip 
# "jupyter server list; exec bash"

