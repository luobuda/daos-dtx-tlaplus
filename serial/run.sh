#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p logs
python3 -B model.py | tee logs/models.txt
python3 -B cache.py | tee logs/cache.txt
python3 -B induction.py | tee logs/proof.txt
