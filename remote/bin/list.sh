#!/bin/bash

set -e

source ~/pytorch-venv/bin/activate

jupyter kernelspec list
jupyter server list
