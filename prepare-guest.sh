#!/bin/bash
set -eu
cd "$(dirname "$0")"
export PYTHONDONTWRITEBYTECODE=1
mkdir -p build/alpine Virtual/system
python3 Virtual/packages.py fetch build/alpine
python3 Virtual/image.py all build/alpine Virtual/system
