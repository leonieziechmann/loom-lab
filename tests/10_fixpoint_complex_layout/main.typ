// ==============================================================================
//  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
//  Tag     : [test] [neu]
//  Section : Anhang D.2
//  KI      : Überwiegend von Hand geschrieben, mit leichter KI-Unterstützung.
// ==============================================================================
#import "../../active_engine.typ": construct-loom
#let loom = construct-loom(<bench-fixpoint-complex>)
#let weave = loom.weave
#let managed-motif = loom.motif.managed
#let v2 = loom.at("comemo-scope", default: false)
#let sc = if v2 { loom.scope } else { none }

// Complex Distributed Cluster Equilibrium & Thermal-Load Balancer
// Multi-tier server clusters with queueing models, thermal dispersion, and dynamic bandwidth allocation.
// Rich layout with nested tables, grids, cards, badges, rotated indicators, and styled wrappers.
// Requires 4-5 iterations to converge to thermal & load equilibrium.

#let metric-sensor(id, base-load, variance) = managed-motif(
  "sensor-" + id,
  ..(if v2 { (scope: { (sc.get)("cluster-traffic"); (sc.get)("ambient-temp") }) } else { (:) }),
  measure: (ctx, _) => {
    let traffic = ctx.at("cluster-traffic", default: 1.0)
    let temp = ctx.at("ambient-temp", default: 22.0)
    // Non-linear load & thermal response curve
    let load = base-load * traffic + (variance * 0.35)
    let heat = (load * 0.72) + (temp * 0.28)
    ((load: load, heat: heat), none)
  },
  none,
)

#let server-node(
  id,
  name,
  capacity: 100.0,
  thermal-limit: 85.0,
  sensors: (),
  ..body
) = managed-motif(
  "server-" + id,
  ..(if v2 { (scope: (sc.get)("server-weights", id)) } else { (:) }),
  measure: (ctx, children) => {
    let global-weights = ctx.at("server-weights", default: (:))
    let assigned-weight = global-weights.at(id, default: 1.0)
    
    // Aggregate sensor data
    let total-load = children.map(c => c.signal.at("load", default: 10.0)).sum(default: 10.0) * assigned-weight
    let max-heat = children.map(c => c.signal.at("heat", default: 25.0)).fold(0.0, (acc, h) => calc.max(acc, h))
    
    // M/M/1 queueing delay model: D = 1 / (mu - lambda)
    let utilization = calc.min(0.98, total-load / capacity)
    let queue-delay = if utilization < 0.95 { 1.0 / (1.0 - utilization) } else { 20.0 }
    
    // Thermal throttle calculation
    let throttle = if max-heat > thermal-limit { (max-heat - thermal-limit) * 0.05 } else { 0.0 }
    let effective-throughput = calc.max(5.0, total-load * (1.0 - throttle))
    
    let public-data = (
      id: id,
      load: total-load,
      heat: max-heat,
      util: utilization,
      delay: queue-delay,
      throughput: effective-throughput,
      capacity: capacity,
    )
    (public-data, public-data)
  },
  draw: (ctx, public, view, body) => [
    #box(
      stroke: 0.5pt + if view.util > 0.85 { rgb(220, 80, 80) } else if view.util > 0.65 { rgb(220, 160, 40) } else { rgb(70, 150, 210) },
      fill: if view.util > 0.85 { rgb(255, 245, 245) } else { rgb(250, 252, 255) },
      inset: 6pt,
      radius: 4pt,
      width: 100%,
    )[
      #grid(
        columns: (1fr, auto),
        [
          *#name* (`#id`)
          #text(8pt, fill: luma(100))[ | Cap: #view.capacity Mops | Queue Delay: #calc.round(view.delay, digits: 2) ms]
        ],
        [
          #box(
            fill: if view.heat > 75.0 { rgb(255, 220, 220) } else { rgb(230, 245, 230) },
            inset: 3pt,
            radius: 2pt,
          )[
            #text(8pt, weight: "bold", fill: if view.heat > 75.0 { red } else { rgb(0, 120, 0) })[
              #calc.round(view.heat, digits: 1) °C
            ]
          ]
        ]
      )
      #v(2pt)
      // Utilization progress bar
      #rect(
        width: 100%,
        height: 5pt,
        fill: luma(230),
        radius: 2pt,
      )[
        #place(top + left)[
          #rect(
            width: calc.min(100%, view.util * 100%),
            height: 5pt,
            fill: if view.util > 0.85 { red } else if view.util > 0.65 { orange } else { rgb(50, 130, 220) },
            radius: 2pt,
          )
        ]
      ]
      #if body != none [
        #v(3pt)
        #body
      ]
    ]
  ],
  sensors.join()
)

#let cluster-pod(
  id,
  region,
  tier: "Primary",
  servers: (),
  ..extra
) = managed-motif(
  "pod-" + id,
  measure: (ctx, children) => {
    let server-nodes = children.filter(c => "throughput" in c.signal)
    let total-throughput = server-nodes.map(s => s.signal.throughput).sum(default: 0.0)
    let avg-util = if server-nodes.len() > 0 {
      server-nodes.map(s => s.signal.util).sum(default: 0.0) / server-nodes.len()
    } else { 0.0 }
    let max-pod-temp = server-nodes.map(s => s.signal.heat).fold(0.0, (acc, h) => calc.max(acc, h))
    
    let pod-data = (
      id: id,
      region: region,
      throughput: total-throughput,
      avg-util: avg-util,
      max-temp: max-pod-temp,
      server-count: server-nodes.len(),
      servers: server-nodes.map(s => s.signal),
    )
    (pod-data, pod-data)
  },
  draw: (ctx, public, view, body) => [
    #block(
      stroke: 1pt + luma(180),
      inset: 8pt,
      radius: 5pt,
      fill: luma(253),
      width: 100%,
    )[
      #grid(
        columns: (auto, 1fr, auto),
        gutter: 8pt,
        [
          #rotate(-90deg)[
            #box(fill: rgb(40, 60, 100), inset: 4pt, radius: 2pt)[
              #text(7pt, fill: white, weight: "bold")[#upper(tier)]
            ]
          ]
        ],
        [
          === Pod #id (#region)
          #text(8.5pt, fill: luma(90))[
            Throughput: *#calc.round(view.throughput, digits: 1) Gbps* | Avg Util: *#(calc.round(view.avg-util * 100, digits: 1))%*
          ]
        ],
        [
          #align(right + top)[
            #text(8.5pt, fill: if view.max-temp > 75.0 { red } else { luma(120) })[
              Peak Temp: *#calc.round(view.max-temp, digits: 1) °C*
            ]
          ]
        ]
      )
      #line(length: 100%, stroke: 0.5pt + luma(220))
      #body
    ]
  ],
  servers.join()
)

#let equilibrium-injector = (ctx, payload) => {
  if payload == none or payload.len() == 0 {
    return (
      cluster-traffic: 1.0,
      ambient-temp: 24.0,
      server-weights: (:),
    )
  }

  // Extract server-level public signals
  let server-list = ()
  for pod in payload {
    if "servers" in pod.signal {
      for s in pod.signal.servers {
        server-list.push(s)
      }
    }
  }

  // Iterative gradient descent for load balancing:
  // High-utilization servers get weight decreased, low-utilization get increased
  let new-weights = (:)
  let total-util = server-list.map(s => s.util).sum(default: 0.0)
  let avg-util = if server-list.len() > 0 { total-util / server-list.len() } else { 0.5 }
  
  for s in server-list {
    let diff = s.util - avg-util
    let current-w = ctx.at("server-weights", default: (:) ).at(s.id, default: 1.0)
    // Dampened proportional adjustment
    let step = -0.35 * diff
    let next-w = calc.max(0.4, calc.min(1.6, current-w + step))
    // Quantize to 2 decimals to guarantee strict fixpoint convergence
    new-weights.insert(s.id, calc.round(next-w, digits: 2))
  }

  // Thermal feedback loop: higher throughput increases ambient data center temp
  let total-tp = server-list.map(s => s.throughput).sum(default: 0.0)
  let raw-temp = 20.0 + (total-tp * 0.015)
  let next-temp = calc.round(raw-temp, digits: 1)

  (
    cluster-traffic: 1.15,
    ambient-temp: next-temp,
    server-weights: new-weights,
  )
}

#weave(
  max-passes: 8,
  injector: equilibrium-injector,
)[
  = Global Cloud Infrastructure Equilibrium & Thermals
  #text(9pt, fill: luma(100))[
    Autonomous load balancing and thermodynamic convergence report across hybrid availability zones.
  ]
  #v(8pt)

  #grid(
    columns: (1fr, 1fr),
    gutter: 12pt,
    [
      #cluster-pod("AZ-EAST-1", "US East (N. Virginia)", tier: "Primary", servers: (
        server-node("srv-e1", "Edge Ingress Gateway 01", capacity: 120.0, thermal-limit: 80.0, sensors: (
          metric-sensor("e1-net", 45.0, 5.0),
          metric-sensor("e1-tls", 35.0, 8.0),
          metric-sensor("e1-cpu", 20.0, 4.0),
        )),
        server-node("srv-e2", "Application Cluster Node A", capacity: 90.0, thermal-limit: 75.0, sensors: (
          metric-sensor("e2-core", 60.0, 12.0),
          metric-sensor("e2-mem", 30.0, 6.0),
        )),
        server-node("srv-e3", "Application Cluster Node B", capacity: 90.0, thermal-limit: 75.0, sensors: (
          metric-sensor("e3-core", 40.0, 7.0),
          metric-sensor("e3-mem", 25.0, 5.0),
        )),
        server-node("srv-e4", "High-Performance Cache 01", capacity: 150.0, thermal-limit: 85.0, sensors: (
          metric-sensor("e4-ram", 85.0, 15.0),
          metric-sensor("e4-io", 40.0, 8.0),
        )),
      ))
      
      #v(8pt)
      #align(center)[
        #box(stroke: 0.5pt + gray, fill: luma(248), inset: 6pt, radius: 3pt)[
          *Zone Status*: Redundant fiber ring operational across all racks.
        ]
      ]
    ],
    [
      #cluster-pod("AZ-WEST-2", "US West (Oregon)", tier: "Secondary", servers: (
        server-node("srv-w1", "Edge Ingress Gateway 02", capacity: 120.0, thermal-limit: 80.0, sensors: (
          metric-sensor("w1-net", 35.0, 6.0),
          metric-sensor("w1-tls", 25.0, 4.0),
        )),
        server-node("srv-w2", "Application Cluster Node C", capacity: 90.0, thermal-limit: 75.0, sensors: (
          metric-sensor("w2-core", 50.0, 10.0),
          metric-sensor("w2-mem", 28.0, 5.0),
        )),
        server-node("srv-w3", "Analytics & Data Pipeline", capacity: 110.0, thermal-limit: 78.0, sensors: (
          metric-sensor("w3-spark", 75.0, 14.0),
          metric-sensor("w3-io", 35.0, 6.0),
        )),
        server-node("srv-w4", "Transactional DB Replica", capacity: 130.0, thermal-limit: 82.0, sensors: (
          metric-sensor("w4-sql", 65.0, 10.0),
          metric-sensor("w4-disk", 45.0, 9.0),
        )),
      ))
      
      #v(8pt)
      #table(
        columns: (1fr, 1fr),
        align: center,
        stroke: 0.5pt + luma(200),
        fill: (x, y) => if y == 0 { luma(235) } else { none },
        [Metric Focus], [Target SLA],
        [P99 Queue Latency], [< 5.0 ms],
        [Max Thermal Cap], [< 85.0 °C],
      )
    ]
  )
]
