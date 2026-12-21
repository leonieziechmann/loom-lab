// v2-08: Error guard fixture (invoked with --input case=closure|op|path; MUST fail cleanly!)
#import "/engines/comemo-scope/setup.typ": construct-loom

#let loom = construct-loom(<v2-08>)
#let (weave, scope: s) = loom
#let managed = loom.motif.managed
#let c = sys.inputs.at("case", default: "closure")

#if c == "closure" {
  weave(managed("bad", scope: ctx => ctx, measure: (_, _) => (1, 1), none))
} else if c == "op" {
  weave(managed("bad", scope: ((op: "bogus"),), measure: (_, _) => (1, 1), none))
} else if c == "path" {
  weave(managed("bad", scope: s.get(), measure: (_, _) => (1, 1), none))
}
