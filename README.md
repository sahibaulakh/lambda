# Tools to work with the lambda.com web site

## Files
| File                   | Description                                            |
|------------------------|--------------------------------------------------------|
|`bin/connect.sh`        | Does a few things: <ol><li>`ssh` to the specified machine</li><li>Forwards port 7000 on which Jupyter is running</li><li>Runs `jupyter server list` so we know which URL to use</li><li>Stays logged in for further commands over `ssh`</li></ol> |



