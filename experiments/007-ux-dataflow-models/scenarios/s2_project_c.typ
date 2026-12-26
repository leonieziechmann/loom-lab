// Scenario 2 (Project Plan + Forward Links + CPM Backward Pass: P2+P3+P6) — Model C: Layered Domains
#import "../engines/model_c_layers.typ": *

// --- 1. Thin Markup Nodes ---

#let program(name, body) = mark(
  "plan", "program",
  draw: (st, _, body) => [
    = #name (Gesamtdauer: #st.duration Tage)
    #body
    #metadata(st)<result>
  ],
  body,
)

#let subproject(id, link: none, body) = mark(
  "plan", "subproject", id: id, data: (link: link),
  draw: (st, _, body) => [
    == #id (Tag #st.start–#st.end)
    #body
  ],
  body,
)

#let task(id, dur, deps: ()) = mark(
  "plan", "task", id: id, data: (dur: dur, deps: deps),
  draw: (st, _, _) => [
    - *#id*: Tag #st.es–#st.ef (Puffer: #st.slack#if st.critical [ · *KRITISCH*])
  ],
  none,
)

// --- 2. Central CPM Domain Solver (all forward & backward logic in ONE place!) ---

#let plan-layer = layer("plan", (dom, _) => {
  let sps = dom.by-kind.at("subproject", default: ())
  let tasks = dom.by-kind.at("task", default: ())
  let sp-by-id = (:)
  for sp in sps { sp-by-id.insert(sp.id, sp) }

  // Forward pass over subprojects (resolves arbitrary forward/backward links!)
  let sp-res = (:)
  let task-es = (:)
  let task-ef = (:)
  let pending = sps
  while pending.len() > 0 {
    let rest = ()
    for sp in pending {
      if sp.data.link != none and sp.data.link not in sp-res {
        rest.push(sp); continue
      }
      let start = if sp.data.link == none { 0 } else { sp-res.at(sp.data.link).end }
      // Resolve tasks inside this subproject in topological order
      let sp-tasks = sp.children.map(cid => dom.nodes.at(str(cid))).filter(n => n.kind == "task")
      let t-pend = sp-tasks
      let sp-end = start
      while t-pend.len() > 0 {
        let t-rest = ()
        for t in t-pend {
          if t.data.deps.any(d => d not in task-ef) { t-rest.push(t); continue }
          let es = if t.data.deps.len() == 0 { start } else {
            t.data.deps.map(d => task-ef.at(d)).fold(0, calc.max)
          }
          let ef = es + t.data.dur
          task-es.insert(t.id, es)
          task-ef.insert(t.id, ef)
          if ef > sp-end { sp-end = ef }
        }
        t-pend = t-rest
      }
      sp-res.insert(sp.id, (id: sp.id, start: start, end: sp-end, sp-tasks: sp-tasks))
    }
    pending = rest
  }

  let duration = sp-res.values().map(s => s.end).fold(0, calc.max)

  // Backward pass (CPM: reverse edges!)
  let sp-succ = (:)
  for sp in sps {
    if sp.data.link != none {
      let cur = sp-succ.at(sp.data.link, default: ())
      cur.push(sp.id)
      sp-succ.insert(sp.data.link, cur)
    }
  }
  let task-succ = (:)
  for t in tasks {
    for d in t.data.deps {
      let cur = task-succ.at(d, default: ())
      cur.push(t.id)
      task-succ.insert(d, cur)
    }
  }

  let sp-ls = (:)
  let task-ls = (:)
  let b-pend = sps
  while b-pend.len() > 0 {
    let b-rest = ()
    for sp in b-pend {
      let succs = sp-succ.at(sp.id, default: ())
      if succs.any(s => s not in sp-ls) { b-rest.push(sp); continue }
      let sp-lf = if succs.len() == 0 { duration } else { succs.map(s => sp-ls.at(s)).fold(duration, calc.min) }
      let tb-pend = sp-res.at(sp.id).sp-tasks
      let min-ls = sp-lf
      while tb-pend.len() > 0 {
        let tb-rest = ()
        for t in tb-pend {
          let ts = task-succ.at(t.id, default: ())
          if ts.any(s => s not in task-ls) { tb-rest.push(t); continue }
          let lf = if ts.len() == 0 { sp-lf } else { ts.map(s => task-ls.at(s)).fold(sp-lf, calc.min) }
          let ls = lf - t.data.dur
          task-ls.insert(t.id, ls)
          if ls < min-ls { min-ls = ls }
        }
        tb-pend = tb-rest
      }
      sp-ls.insert(sp.id, min-ls)
    }
    b-pend = b-rest
  }

  // Package final per-node render states
  let nodes = (:)
  let out-sps = ()
  for sp in sps {
    let r = sp-res.at(sp.id)
    let info = (id: r.id, start: r.start, end: r.end)
    out-sps.push(info)
    nodes.insert(str(sp.nid), info)
  }
  let out-tasks = ()
  for t in tasks {
    let es = task-es.at(t.id)
    let ef = task-ef.at(t.id)
    let slack = task-ls.at(t.id) - es
    let info = (id: t.id, es: es, ef: ef, slack: slack, critical: slack == 0)
    out-tasks.push(info)
    nodes.insert(str(t.nid), info)
  }
  let prog = dom.by-kind.at("program").at(0)
  let summary = (duration: duration, subprojects: out-sps, tasks: out-tasks)
  nodes.insert(str(prog.nid), summary)
  summary + (nodes: nodes)
})

// --- 3. User Document ---

#weave(layers: (plan-layer,), program("Release 2.0")[
  #subproject("TP-B", link: "TP-A")[
    #task("b1", 4)
    #task("b2", 2)
    #task("b3", 3, deps: ("b1", "b2"))
  ]
  #subproject("TP-A")[
    #task("a1", 3)
    #task("a2", 5, deps: ("a1",))
  ]
  #subproject("TP-C", link: "TP-B")[
    #task("c1", 2)
  ]
])
