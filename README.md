# Tools to work with the lambda.com web site

1. All this code was generated with Claude Code and then modified a little bit.
2. Use the following command to download Gutenberg data set:
```
rsync -avzm \
  --include="*/" \
  --exclude="*/old/*" \
  --include="*.txt" \
  --exclude="*" \
  rsync.ibiblio.org::gutenberg ./gutenberg_txt/
```

## Files
| File                                | Description                                            |
|-------------------------------------|--------------------------------------------------------|
|`bin/connect.sh`                     | Does a few things: <ol><li>`ssh` to the specified machine</li><li>Copies file `~/lambda.env` with some API keys to `~/.env` on the remote machine.</li><li>Forwards the following ports:<ul><li>8888 - Jupyter server.</li><li>8080 - Google model-explorer server.</li><li>6006 - TensorBoard.</li></ul></li><li>Stays logged in for further commands over `ssh`</li></ol> |
|`bin/fromremote.sh`                  | Copies everything in the remote filesystem to local    |
|`bin/toremote.sh`                    | Copies in the reverse direction.                       |
|`src/lambda/available_instances.py`  | List all instances available below a certain price/hour|
|`src/lambda/lambda_terminate_all.py` | Terminate all active instances.                        |
|`src/lambda/my_instances.py`         | List instances that I have allocated.                  |
|`src/lambda/my_filesystems.py`       | List active filesystems that I am paying for.          |        
|`src/lambda/create_instance.py`      | Create a new instance on lambda.com.                   |
|`remote/bin/setup_env.sh`            | Script to set up PyTorch or Tensorflow/JAX and associated packages. This gets run automatically when the instance is created.|
|`remote/bin/install_mdcat.sh`        | Installs the `mdcat` Markdown viewer. Run by `setup_pytorch_env.sh` at the end.|
|`remote/bin/list.sh`                 | List Jupyter server details on the remote machine.     |



