# Tools to work with the lambda.com web site

## Files
| File                   | Description                                            |
|------------------------|--------------------------------------------------------|
|`bin/connect.sh`        | Does a few things: <ul><li>`ssh` to the specified machine</li><li>Forward port 7000 on which Jupyter is running</li><li>Run `jupyter server list` so we know which URL to use</li><li>Stays logged in for further commands over `ssh`</li></ul> |



