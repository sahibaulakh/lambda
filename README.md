# Tools to work with the lambda.com web site

1. Must select "Python (Lambda Stack + ONNX)" kernel in PyCharm for things to work!

## Files
| File                                | Description                                            |
|-------------------------------------|--------------------------------------------------------|
|`bin/connect.sh`                     | Does a few things: <ol><li>`ssh` to the specified machine</li><li>Forwards port 7000 on which Jupyter is running</li><li>Runs `jupyter server list` so we know which URL to use</li><li>Stays logged in for further commands over `ssh`</li></ol> |
|`bin/fromremote.sh`                  | Copies everything in remote filesystem to local        |
|`bin/toremote.sh`                    | Copies in reverse direction (not tested)               |
|`src/lambda/available_instances.py`  | List all instances available below a certain price/hour|
|`src/lambda/lambda_terminate_all.py` | Terminate all active instances.                        |
|`src/lambda/my_instances.py`         | List instances that I have allocated.                  |
|`src/lambda/my_filesystems.py`       | List active filesystems that I am paying for.          |        
|`src/lambda/create_instance.py`      | Create a new instance on lambda.com.                   |
|`remote/bin/setup-model-explorer.sh` | Script to set up other packages on remote machine. This is the recommended way of adding new packages. |
|`remote/bin/list.sh`                 | List Jupyter server details on remote machine.         |



