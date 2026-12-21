#import "runtime_hier.typ" as rt
#import "local_fixpoint_hier.typ": render-bench
// Line 4 MUST be `tracked-weave` so trace_analyze_series.py detects weave time!
#let tracked-weave(fn, ..args) = fn(..args)

#let weave(..args) = tracked-weave(rt.weave.with(key: <bench-suite>), ..args)
#render-bench(weave, key: <bench-suite>)
