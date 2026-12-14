# Tools to work with the lambda.com web site

1. Must select "Python (Lambda Stack + ONNX)" kernel in PyCharm for things to work!

## Files
| File                                | Description                                            |
|-------------------------------------|--------------------------------------------------------|
|`bin/connect.sh`                     | Does a few things: <ol><li>`ssh` to the specified machine</li><li>Copies file `lambda.env` with some API keys to the remote machine.</li><li>Forwards port 8888 on which Jupyter is running, 8080 for model-explorer and 6006 for TensorBoard.</li><li>Stays logged in for further commands over `ssh`</li></ol> |
|`bin/fromremote.sh`                  | Copies everything in remote filesystem to local        |
|`bin/toremote.sh`                    | Copies in reverse direction.                           |
|`src/lambda/available_instances.py`  | List all instances available below a certain price/hour|
|`src/lambda/lambda_terminate_all.py` | Terminate all active instances.                        |
|`src/lambda/my_instances.py`         | List instances that I have allocated.                  |
|`src/lambda/my_filesystems.py`       | List active filesystems that I am paying for.          |        
|`src/lambda/create_instance.py`      | Create a new instance on lambda.com.                   |
|`remote/bin/setup_pytorch_env.sh`    | Script to set up PyTorch and other packages. This gets run automatically when the instance is created.|
|`remote/bin/list.sh`                 | List Jupyter server details on remote machine.         |



