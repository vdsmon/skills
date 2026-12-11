#!/usr/bin/env bash
set -eu
cd "$(dirname "$0")"
python3 -m unittest -v test_trellis_scan
