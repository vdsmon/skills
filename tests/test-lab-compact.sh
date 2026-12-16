#!/usr/bin/env bash
set -eu
cd "$(dirname "$0")/.."
python3 -B tests/test_lab_compact.py
