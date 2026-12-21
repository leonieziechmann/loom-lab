// ==============================================================================
//  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
//  Tag     : [test] [neu]
//  Section : Anhang D.2
//  KI      : Überwiegend von Hand geschrieben, mit leichter KI-Unterstützung.
// ==============================================================================
#import "../../active_engine.typ": construct-loom
#let loom = construct-loom(<bench-fixpoint-dag>)
#let weave = loom.weave
#let managed-motif = loom.motif.managed
#let v2 = loom.at("comemo-scope", default: false)
#let sc = if v2 { loom.scope } else { none }

// A multi-stage Project Dependency Graph (DAG)
// Each task computes its earliest start time based on the finish times of its dependencies.
// Since the dependency graph has a depth of 4 levels, it takes 4 passes to propagate all timestamps to a fixpoint.

#let task-item(id, name, duration: 1, depends-on: ()) = managed-motif(
  "task-" + id,
  ..(if v2 { (scope: depends-on.map(d => (sc.get)("schedule", d)).join()) } else { (:) }),
  measure: (ctx, children) => {
    let schedule = ctx.at("schedule", default: (:))
    let start-time = 0
    for dep in depends-on {
      let dep-finish = schedule.at(dep, default: 0)
      if dep-finish > start-time {
        start-time = dep-finish
      }
    }
    let finish-time = start-time + duration
    let data = (id: id, name: name, start: start-time, finish: finish-time, duration: duration, deps: depends-on)
    (data, data)
  },
  draw: (ctx, public, view, body) => [
    #box(
      width: 100%,
      stroke: 0.5pt + rgb(100, 150, 220),
      fill: if view.deps.len() == 0 { rgb(240, 248, 255) } else { rgb(250, 250, 255) },
      inset: 4pt,
      radius: 3pt,
    )[
      #grid(columns: (1.5fr, 1fr, 1fr),
        [*#view.name* (`#view.id`)],
        [Days: #view.start -- #view.finish (#view.duration d)],
        [Deps: #if view.deps.len() > 0 { view.deps.join(", ") } else { [none] }]
      )
    ]
  ],
  none
)

#let dag-injector = (ctx, payload) => {
  let schedule = (:)
  if payload != none and payload.len() > 0 {
    for item in payload {
      let sig = item.signal
      schedule.insert(sig.id, sig.finish)
    }
  }
  (schedule: schedule)
}

#weave(
  max-passes: 8,
  injector: dag-injector,
)[
  = Software Engineering Sprint Schedule (DAG Fixpoint)
  
  == Phase 1: Specifications & Architecture (Level 0)
  #stack(spacing: 4pt,
    task-item("spec", "Requirements Specification", duration: 3, depends-on: ()),
    task-item("arch", "System Architecture & API Specs", duration: 4, depends-on: ()),
    task-item("db-design", "Database Schema & Migration Plan", duration: 2, depends-on: ()),
  )
  
  == Phase 2: Core Foundation & Infrastructure (Level 1)
  #stack(spacing: 4pt,
    task-item("db-impl", "Database Implementation", duration: 3, depends-on: ("db-design",)),
    task-item("auth", "Authentication & Security Layer", duration: 4, depends-on: ("arch",)),
    task-item("api-gw", "API Gateway & Routing Engine", duration: 5, depends-on: ("arch",)),
    task-item("infra", "Cloud Infrastructure Setup", duration: 3, depends-on: ("spec",)),
  )
  
  == Phase 3: Domain Services & UI Components (Level 2)
  #stack(spacing: 4pt,
    task-item("user-svc", "User Management Service", duration: 4, depends-on: ("auth", "db-impl")),
    task-item("billing-svc", "Billing & Invoicing Engine", duration: 6, depends-on: ("auth", "db-impl")),
    task-item("frontend-core", "Frontend Design System & Shell", duration: 5, depends-on: ("api-gw", "infra")),
    task-item("worker-queue", "Async Task Queue & Workers", duration: 3, depends-on: ("api-gw", "db-impl")),
  )
  
  == Phase 4: Integration & Features (Level 3)
  #stack(spacing: 4pt,
    task-item("checkout-ui", "Checkout & Payment Frontend", duration: 4, depends-on: ("billing-svc", "frontend-core")),
    task-item("dashboard-ui", "User Analytics Dashboard", duration: 5, depends-on: ("user-svc", "frontend-core")),
    task-item("e2e-tests", "End-to-End Test Suite", duration: 3, depends-on: ("user-svc", "billing-svc", "worker-queue")),
  )

  == Phase 5: QA, Security Audit & Launch (Level 4)
  #stack(spacing: 4pt,
    task-item("security-audit", "External Penetration Testing", duration: 4, depends-on: ("e2e-tests", "checkout-ui")),
    task-item("staging-deploy", "Staging Deployment & Verification", duration: 2, depends-on: ("checkout-ui", "dashboard-ui")),
    task-item("prod-release", "Production Launch & Traffic Cutover", duration: 1, depends-on: ("security-audit", "staging-deploy")),
  )
]
