// Herkunft: neu in der Bachelorarbeit – Varianten des Zugriffs auf Systemfelder (Abschnitt 6.3).
#import "../harness.typ": tracked-bench, get-input

// Configuration via sys.inputs
#let variant = get-input("variant", "current_set_sys")
#let item-count = get-input("size", 1000)
#let repeat = get-input("repeat", 1)

// Baseline empty Loom context
#let base-context = (
  user_var1: "abc",
  user_var2: 123,
  sys: (
    path: (),
    debug: false,
    relative-id: 0,
    pass: "init",
  ),
)

#let base-flat-context = (
  user_var1: "abc",
  user_var2: 123,
  "__sys_path": (),
  "__sys_debug": false,
  "__sys_relative-id": 0,
  "__sys_pass": "init",
)

#let base-tuple-context = (
  (user_var1: "abc", user_var2: 123),
  (path: (), debug: false, relative-id: 0, pass: "init"),
)

// Implementations
#let run-current-set-sys(base-ctx, n) = {
  let ctx = base-ctx
  let out = ()
  for i in range(n) {
    let sys = ctx.at("sys", default: (:))
    sys.insert("relative-id", i)
    ctx.insert("sys", sys)
    out.push(ctx.sys.at("relative-id"))
  }
  out
}

#let run-direct-inplace-sys(base-ctx, n) = {
  let ctx = base-ctx
  let out = ()
  for i in range(n) {
    let c = ctx
    c.sys.insert("relative-id", i)
    out.push(c.sys.at("relative-id"))
  }
  out
}

#let run-dict-merge-sys(base-ctx, n) = {
  let ctx = base-ctx
  let out = ()
  for i in range(n) {
    let c = ctx + (sys: ctx.sys + (relative-id: i))
    out.push(c.sys.relative-id)
  }
  out
}

#let run-flat-context(base-flat, n) = {
  let ctx = base-flat
  let out = ()
  for i in range(n) {
    let c = ctx
    c.insert("__sys_relative-id", i)
    out.push(c.at("__sys_relative-id"))
  }
  out
}

#let run-tuple-context(base-tuple, n) = {
  let user-ctx = base-tuple.at(0)
  let out = ()
  for i in range(n) {
    let ctx = (user-ctx, (relative-id: i))
    out.push(ctx.at(1).relative-id)
  }
  out
}

#let run-get-sys-field(base-ctx, n) = {
  let sum = 0
  for _ in range(n) {
    let sys = base-ctx.at("sys", default: none)
    let val = if sys == none { false } else { sys.at("debug", default: false) }
    if val { sum += 1 }
  }
  sum
}

#let run-direct-sys-lookup(base-ctx, n) = {
  let sum = 0
  for _ in range(n) {
    let val = base-ctx.sys.at("debug", default: false)
    if val { sum += 1 }
  }
  sum
}

#let execute(v, n) = {
  if v == "current_set_sys" or v == "current-set-sys" or v == "current" {
    run-current-set-sys(base-context, n)
  } else if v == "direct_inplace_sys" or v == "direct-inplace-sys" or v == "inplace" {
    run-direct-inplace-sys(base-context, n)
  } else if v == "dict_merge_sys" or v == "dict-merge-sys" or v == "merge" {
    run-dict-merge-sys(base-context, n)
  } else if v == "flat_context" or v == "flat-context" or v == "flat" {
    run-flat-context(base-flat-context, n)
  } else if v == "tuple_context" or v == "tuple-context" or v == "tuple" {
    run-tuple-context(base-tuple-context, n)
  } else if v == "get_sys_field" or v == "get-sys-field" {
    run-get-sys-field(base-context, n)
  } else if v == "direct_sys_lookup" or v == "direct-sys-lookup" {
    run-direct-sys-lookup(base-context, n)
  } else {
    panic("Unknown variant: " + v)
  }
}

// Tracked execution wrapper
#let result = tracked-bench(() => {
  let res = none
  for _ in range(repeat) {
    res = execute(variant, item-count)
  }
  res
})

#metadata(if type(result) == array { result.len() } else { result })
