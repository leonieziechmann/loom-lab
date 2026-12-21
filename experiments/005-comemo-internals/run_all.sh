#!/usr/bin/env sh
set -eu
python3 -u experiments/005-comemo-internals/probe_eviction_ram.py
python3 -u experiments/005-comemo-internals/probe_followups.py
python3 -u experiments/005-comemo-internals/plot_eviction_ram.py
