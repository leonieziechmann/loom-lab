// ==============================================================================
//  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
//  Tag     : [test] [neu]
//  Section : Anhang D.2
//  KI      : Überwiegend von Hand geschrieben, mit leichter KI-Unterstützung.
// ==============================================================================
#import "../../active_engine.typ": construct-loom
#let loom = construct-loom(<bench-showcase>)
#let weave = loom.weave
#let managed-motif = loom.motif.managed
#let compute-motif = loom.motif.compute
#let content-motif = loom.motif.content
#let data-motif = loom.motif.data

#let invoice(title: "Invoice", ..body) = managed-motif(
  "invoice",
  measure: (ctx, children) => {
    let items = children.filter(c => c.kind == "item")
    let total = items.map(i => i.signal.price * i.signal.qty).sum(default: 0)
    let count = items.len()
    ((total: total, count: count), (total: total, count: count))
  },
  draw: (ctx, public, view, body) => [
    #block(stroke: 1pt + black, inset: 10pt, radius: 4pt)[
      = #title
      *Items:* #view.count | *Total:* #view.total €
      #line(length: 100%)
      #body
    ]
  ],
  body.pos().join()
)

#let item(name, price: 0, qty: 1) = managed-motif(
  "item",
  measure: (ctx, children) => {
    let item-data = (name: name, price: price, qty: qty)
    (item-data, item-data)
  },
  draw: (ctx, public, view, body) => [
    #grid(columns: (2fr, 1fr, 1fr, 1fr), gutter: 1em)[
      #name
    ][
      #price €
    ][
      x #qty
    ][
      = #(price * qty) €
    ]
  ],
  none
)

#let section(title, ..body) = managed-motif(
  "section",
  measure: (ctx, children) => {
    let sum = children.map(c => c.signal.at("total", default: c.signal.at("price", default: 0))).sum(default: 0)
    ((total: sum), (total: sum))
  },
  draw: (ctx, public, view, body) => [
    #block(fill: luma(240), inset: 8pt, radius: 4pt)[
      == #title (Subtotal: #view.total €)
      #body
    ]
  ],
  body.pos().join()
)

#weave[
  #invoice(title: "Master Project Invoice")[
    #section("Design Phase")[
      #item("Wireframing", price: 150, qty: 2)
      #item("UI Mockups", price: 300, qty: 1)
      #item("Design System", price: 500, qty: 1)
    ]

    #section("Development Phase")[
      #item("Frontend Architecture", price: 800, qty: 1)
      #item("Backend API", price: 1000, qty: 1)
      #item("Database Schema", price: 400, qty: 1)
      #item("Integration Testing", price: 350, qty: 2)
    ]

    #section("Deployment & QA")[
      #item("CI/CD Pipeline", price: 250, qty: 1)
      #item("Security Audit", price: 600, qty: 1)
      #item("Documentation", price: 200, qty: 2)
    ]
  ]
]
