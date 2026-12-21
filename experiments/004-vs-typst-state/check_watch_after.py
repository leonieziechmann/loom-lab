#!/usr/bin/env python3
"""Quick incremental watch check for comemo-scope on S=160, links=0.3 after cold optimizations."""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import bench_vs_state as bvs

typst = "typst"
v = bvs.Variant("loom:comemo-scope:scope")
knobs = {"subprojects": "160", "links": "0.3", "link-dir": "back"}
tgt = bvs.find_target(typst, knobs)
clean = bvs.run_watch_session(typst, v, knobs, tgt, "S160_after", rounds=3, with_timings=False)
print(
    f"AFTER S160_back03 watch (comemo-scope): "
    f"init={clean['initial_ms']}ms  static={clean['static_ms']}ms  "
    f"tail={clean['tail_ms']}ms  signal={clean['signal_ms']}ms  "
    f"end={clean['end_ms']}ms  VmHWM={clean['vmhwm_mb']}MB",
    flush=True,
)
