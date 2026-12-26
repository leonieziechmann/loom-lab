// ==============================================================================
//  Loom v3 · 100% Pure-Typst Visual Debugger & Zero-Displacement X-Ray
// ==============================================================================
// ZERO external dependencies (no CeTZ, no Fletcher, no Python, no Browser!).
// Provides 5 complementary pure-Typst visualizations:
//   1. `xray-page(mode: "gutter" | "boxes" | "errors")` — Non-invasive Zero-
//      Displacement overlay via `<loom-xray>` anchors + `page(foreground/background)`
//      + 1D collision-free margin badges + multi-page gutter brackets + inline pills!
//   2. `diagnostics(trace)` — Structured Matcher-Diff & Provenance Error Cards
//   3. `graph(trace)`       — Pure-Typst Vector 4-Channel Dependency & WCC Graph
//   4. `tree(trace)`        — Collapsing Motif Tree + 5-Layer Node Inspector
//   5. `health(trace)`      — Comemo & Architecture Health Dashboard + Lints
//   6. `report(doc, ...)`   — All-in-one appendix pages!

#import "dev.typ"

// --- Palette (high-contrast print & screen friendly) ---
#let _C_SCOPE  = rgb("#2563eb") // Blue   (downward scope)
#let _C_AGG    = rgb("#16a34a") // Green  (upward aggregate / OK)
#let _C_LINK   = rgb("#d97706") // Amber  (lateral pre.link / WCC / warning)
#let _C_POST   = rgb("#7c3aed") // Violet (post-stage broadcast)
#let _C_ERR    = rgb("#dc2626") // Red    (error / cycle)
#let _C_SLATE  = rgb("#334155")
#let _C_MUTED  = rgb("#64748b")
#let _C_BORDER = rgb("#cbd5e1")
#let _C_BG     = rgb("#f8fafc")

#let _SCHEMA_PALETTE = (
  rgb("#2563eb"),
  rgb("#0d9488"),
  rgb("#7c3aed"),
  rgb("#d97706"),
  rgb("#db2777"),
  rgb("#0284c7"),
  rgb("#4f46e5"),
)

#let _kind-color(kind, status) = {
  if status == "error"   { return _C_ERR }
  if status == "warning" { return _C_LINK }
  if kind == none { return _C_SLATE }
  let h = 0
  for b in bytes(kind) { h = calc.rem(h * 31 + b, 997) }
  _SCHEMA_PALETTE.at(calc.rem(h, _SCHEMA_PALETTE.len()))
}

#let _pill(text-body, col, fill-alpha: 12%) = box(
  fill: col.transparentize(100% - fill-alpha),
  stroke: 0.6pt + col.transparentize(35%),
  radius: 3pt,
  inset: (x: 4pt, y: 1.5pt),
  text(size: 7pt, weight: "bold", fill: col, text-body),
)

#let _section-header(title, subtitle) = block(
  width: 100%,
  below: 8pt,
  stroke: (bottom: 1pt + _C_BORDER),
  inset: (bottom: 5pt),
)[
  #text(size: 13pt, weight: "bold", fill: _C_SLATE)[#title]
  #if subtitle != none [\ #text(size: 8pt, fill: _C_MUTED)[#subtitle]]
]

// ============================================================================
// 1. ZERO-DISPLACEMENT NON-INVASIVE X-RAY OVERLAY (`page.foreground/background`)
// ============================================================================
// Guarantees 0.00pt layout shift on tables, multi-column grids, inline motifs,
// and multi-page containers by drawing strictly on the page foreground/background
// using invisible `<loom-xray>` start/end location anchors!

#let _collect-page-spans(page-num, mode) = {
  let markers = query(<loom-xray>)
  let starts = (:)
  let ends = (:)
  for mk in markers {
    let v = mk.value
    if type(v) != dictionary or "__loom_xray" not in v { continue }
    let pos = mk.location().position()
    if v.__loom_xray == "start" {
      starts.insert(v.uid, (meta: v, pos: pos))
    } else if v.__loom_xray == "end" {
      ends.insert(v.uid, pos)
    }
  }

  let spans = ()
  for (uid, s) in starts {
    if uid not in ends { continue }
    let sp = s.pos
    let ep = ends.at(uid)
    if ep.page < page-num or sp.page > page-num { continue }
    let meta = s.meta
    if mode == "errors" and meta.status == "ok" { continue }
    let is-inline = sp.page == ep.page and calc.abs(ep.y - sp.y) < 3pt and ep.x > sp.x + 2pt
    spans.push((
      uid: uid,
      meta: meta,
      sp: sp,
      ep: ep,
      is-inline: is-inline,
      starts-here: sp.page == page-num,
      ends-here: ep.page == page-num,
    ))
  }
  spans
}

#let _render-xray-layer(mode: "gutter", layer: "foreground", margin-left: 18mm, margin-right: 18mm, margin-top: 16mm, margin-bottom: 16mm) = context {
  let p = here().page()
  let pw = page.width
  let ph = page.height
  let spans = _collect-page-spans(p, mode)

  // Subtle background tints ONLY in `background` layer (never obscures text!)
  if layer == "background" {
    for sp in spans {
      let col = _kind-color(sp.meta.kind, sp.meta.status)
      if sp.is-inline {
        let w = sp.ep.x - sp.sp.x
        place(top + left, dx: sp.sp.x - 1pt, dy: sp.sp.y - 8.5pt,
          rect(width: w + 2pt, height: 11.5pt, radius: 2pt, fill: col.transparentize(88%), stroke: none))
      } else if mode == "boxes" or sp.meta.status != "ok" {
        let y0 = if sp.starts-here { calc.max(margin-top - 2pt, sp.sp.y - 1pt) } else { margin-top - 2pt }
        let y1 = if sp.ends-here   { calc.min(ph - margin-bottom + 2pt, sp.ep.y + 1pt) } else { ph - margin-bottom + 2pt }
        let h = calc.max(10pt, y1 - y0)
        // Depth-staggered horizontal inset so nested boxes frame cleanly!
        let outset = calc.max(0pt, (3 - calc.min(3, sp.meta.depth)) * 3.2pt)
        let x0 = calc.max(8mm, margin-left - outset)
        let x1 = calc.min(pw - 8mm, pw - margin-right + outset)
        let alpha = if sp.meta.status == "error" { 92% } else if sp.meta.status == "warning" { 92% } else { 96% }
        place(top + left, dx: x0, dy: y0,
          rect(width: x1 - x0, height: h, radius: 3pt, fill: col.transparentize(alpha), stroke: none))
      }
    }
    return
  }

  // FOREGROUND LAYER: crisp rails/frames + 1D collision-free margin badges!
  // 1. Top status ribbon in top margin (0pt displacement!)
  let err-cnt = spans.filter(s => s.meta.status == "error").len()
  let warn-cnt = spans.filter(s => s.meta.status == "warning").len()
  let rib-col = if err-cnt > 0 { _C_ERR } else if warn-cnt > 0 { _C_LINK } else { _C_SCOPE }
  place(top + left, dx: 6mm, dy: 4mm, box(
    fill: rib-col.transparentize(90%),
    stroke: 0.5pt + rib-col.transparentize(40%),
    radius: 3pt,
    inset: (x: 6pt, y: 2pt),
    text(size: 6.5pt, weight: "bold", fill: rib-col)[
      LOOM X-RAY (#mode) · Seite #p · #spans.len() sichtbare Motifs#if err-cnt > 0 [ · #err-cnt Fehler]#if warn-cnt > 0 [ · #warn-cnt Warn.] · 0.00pt Layout-Shift
    ],
  ))

  // 2. Collect badges for right-margin 1D collision-free lane!
  let badges = ()

  for sp in spans {
    let m = sp.meta
    let col = _kind-color(m.kind, m.status)
    let stroke-w = if m.status == "error" { 1.1pt } else if m.status == "warning" { 0.9pt } else { 0.7pt }

    if sp.is-inline {
      // Tight inline underline/pill directly around inline motif (e.g., table cell or inline text)
      let w = sp.ep.x - sp.sp.x
      place(top + left, dx: sp.sp.x - 1pt, dy: sp.sp.y - 8.5pt,
        rect(width: w + 2pt, height: 11.5pt, radius: 2pt, fill: none, stroke: stroke-w + col.transparentize(20%)))
      // Only emit margin badge for inline motifs if error/warning (keeps dense tables crystal clear!)
      if m.status != "ok" {
        badges.push((y: sp.sp.y - 4pt, anchor-x: sp.ep.x + 1pt, col: col, meta: m, cont: false))
      }
    } else {
      let y0 = if sp.starts-here { calc.max(margin-top - 2pt, sp.sp.y - 1pt) } else { margin-top - 2pt }
      let y1 = if sp.ends-here   { calc.min(ph - margin-bottom + 2pt, sp.ep.y + 1pt) } else { ph - margin-bottom + 2pt }
      let h = calc.max(10pt, y1 - y0)

      if mode == "gutter" {
        // Staggered vertical Gutter Bracket in the LEFT margin — ZERO interference with tables/columns!
        let lane-x = calc.max(4mm, margin-left - 3.5mm - calc.min(4, m.depth) * 2.4mm)
        let tick = 2.4mm
        // Vertical rail
        place(top + left, dx: lane-x, dy: y0, line(start: (0pt, 0pt), end: (0pt, h), stroke: (paint: col, thickness: stroke-w + 0.4pt, dash: if not sp.starts-here and not sp.ends-here { "densely-dashed" } else { none })))
        // Top cap (or continuation arrow)
        if sp.starts-here {
          place(top + left, dx: lane-x, dy: y0, line(start: (0pt, 0pt), end: (tick, 0pt), stroke: stroke-w + col))
        } else {
          place(top + left, dx: lane-x - 2.5pt, dy: y0 - 7pt, text(size: 6pt, weight: "bold", fill: col)[↑])
        }
        // Bottom cap (or continuation arrow)
        if sp.ends-here {
          place(top + left, dx: lane-x, dy: y1, line(start: (0pt, 0pt), end: (tick, 0pt), stroke: stroke-w + col))
        } else {
          place(top + left, dx: lane-x - 2.5pt, dy: y1 + 1pt, text(size: 6pt, weight: "bold", fill: col)[↓])
        }
        // Error/warning gets an extra crisp border around content width
        if m.status != "ok" {
          let bx0 = margin-left - 2pt
          let bx1 = pw - margin-right + 2pt
          place(top + left, dx: bx0, dy: y0,
            rect(width: bx1 - bx0, height: h, radius: 3pt, fill: none, stroke: (paint: col, thickness: 1pt, dash: "dashed")))
        }
        badges.push((y: y0 + 2pt, anchor-x: pw - margin-right + 2pt, col: col, meta: m, cont: not sp.starts-here))
      } else {
        // "boxes" or "errors" mode: depth-staggered outset frames
        let outset = calc.max(0pt, (3 - calc.min(3, m.depth)) * 3.2pt)
        let x0 = calc.max(8mm, margin-left - outset)
        let x1 = calc.min(pw - 8mm, pw - margin-right + outset)
        let st-top    = if sp.starts-here { stroke-w + col } else { (paint: col.transparentize(40%), thickness: 0.6pt, dash: "dashed") }
        let st-bottom = if sp.ends-here   { stroke-w + col } else { (paint: col.transparentize(40%), thickness: 0.6pt, dash: "dashed") }
        place(top + left, dx: x0, dy: y0,
          rect(
            width: x1 - x0, height: h, radius: 2.5pt, fill: none,
            stroke: (left: stroke-w + col, right: stroke-w + col, top: st-top, bottom: st-bottom),
          ))
        badges.push((y: y0 + 2pt, anchor-x: x1, col: col, meta: m, cont: not sp.starts-here))
      }
    }
  }

  // 3. 1D Collision-Free Sweep for Right-Margin Badges (fits even narrow 20mm DIN-5008 margins!)
  let sorted = badges.sorted(key: b => b.y / 1pt)
  let narrow = margin-right <= 22mm
  let badge-x = pw - margin-right + (if narrow { 2mm } else { 3.5mm })
  let max-bw = calc.max(13mm, margin-right - (if narrow { 3mm } else { 5mm }))
  let badge-fs = if narrow { 5.2pt } else { 6pt }
  let max-chars = if narrow { 12 } else { 16 }
  let next-y = margin-top - 2pt
  let min-gap = if narrow { 11pt } else { 12.5pt }

  for b in sorted {
    let by = calc.max(b.y, next-y)
    if by > ph - margin-bottom - 6pt { break }
    next-y = by + min-gap
    let m = b.meta
    let col = b.col

    place(top + left, dx: 0pt, dy: 0pt,
      curve(
        stroke: 0.45pt + col.transparentize(45%),
        curve.move((b.anchor-x, b.y + 4pt)),
        curve.line((badge-x - 1pt, by + 4pt)),
      ))

    let prefix = if m.status == "error" { "✗ " } else if m.status == "warning" { "! " } else if m.has-post { "↷ " } else { "" }
    let suffix = if m.err-count > 0 { " (" + str(m.err-count) + ")" } else if b.cont { " ↑" } else { "" }
    let mid = m.at("id", default: none)
    let short-lbl = if mid != none {
      let ids = str(mid)
      let ks = if m.kind.len() > 6 { m.kind.slice(0, 5) + "." } else { m.kind }
      let comb = ks + ":" + ids
      if comb.len() > max-chars { comb.slice(0, max-chars - 2) + ".." } else { comb }
    } else if m.label.len() > max-chars {
      m.label.slice(0, max-chars - 2) + ".."
    } else {
      m.label
    }

    place(top + left, dx: badge-x, dy: by, box(
      width: auto,
      fill: col.transparentize(88%),
      stroke: 0.6pt + col.transparentize(30%),
      radius: 2.5pt,
      inset: (x: if narrow { 2.5pt } else { 3.5pt }, y: 1.4pt),
      text(size: badge-fs, weight: "bold", fill: col)[#prefix#short-lbl#suffix],
    ))
  }
}

/// Page show-rule helper that attaches Zero-Displacement X-Ray layers!
/// Use as: `#show: debug.xray-page(mode: "gutter")` (or via `weave(..., mode: "dev", xray: "gutter")`).
#let xray-page(mode: "gutter", margin-left: 22mm, margin-right: 34mm, margin-top: 16mm, margin-bottom: 16mm, doc) = {
  if mode == "none" { return doc }
  set page(
    background: _render-xray-layer(mode: mode, layer: "background", margin-left: margin-left, margin-right: margin-right, margin-top: margin-top, margin-bottom: margin-bottom),
    foreground: _render-xray-layer(mode: mode, layer: "foreground", margin-left: margin-left, margin-right: margin-right, margin-top: margin-top, margin-bottom: margin-bottom),
  )
  doc
}

// ============================================================================
// 2. DIAGNOSTICS & MATCHER-DIFF REPORT PAGE (`debug.diagnostics`)
// ============================================================================

#let diagnostics(trace) = {
  let diags = trace.diagnostics
  let st = trace.stats

  _section-header(
    "Loom Dev Diagnostics & Type-Check Report",
    "Gesammelte Schema-, Struktur-, Kontext-, Link- & Invarianten-Befunde inkl. Provenance (Herkunft)",
  )

  // KPI strip
  grid(
    columns: (1fr, 1fr, 1fr, 1fr),
    gutter: 6pt,
    ..((
      ("Fehler", str(st.errors), if st.errors > 0 { _C_ERR } else { _C_AGG }),
      ("Warnungen", str(st.warnings), if st.warnings > 0 { _C_LINK } else { _C_AGG }),
      ("Motifs (Draw / Data)", str(st.total-motifs) + " (" + str(st.drawing-motifs) + "/" + str(st.data-motifs) + ")", _C_SCOPE),
      ("WCCs (Zyklen)", str(st.wcc-count) + " (" + str(st.cyclic-wccs) + ")", if st.cyclic-wccs > 0 { _C_ERR } else { _C_POST }),
    ).map(((lbl, val, col)) => block(
      width: 100%, fill: _C_BG, stroke: (left: 2.5pt + col, rest: 0.5pt + _C_BORDER), radius: 4pt, inset: 7pt,
    )[
      #text(size: 7pt, fill: _C_MUTED)[#lbl] \
      #text(size: 11pt, weight: "bold", fill: col)[#val]
    ]))
  )
  v(8pt)

  if diags.len() == 0 {
    block(width: 100%, fill: _C_AGG.transparentize(90%), stroke: 0.8pt + _C_AGG, radius: 5pt, inset: 10pt)[
      #text(size: 9pt, weight: "bold", fill: _C_AGG)[✓ Alle Schema-, Struktur-, Matcher-Typ-, Link- und Invarianten-Prüfungen bestanden!]
    ]
    return
  }

  for (i, d) in diags.enumerate() {
    let col = if d.severity == "error" { _C_ERR } else { _C_LINK }
    let tag = if d.severity == "error" { "ERROR" } else { "WARN" }
    block(
      width: 100%,
      breakable: false,
      below: 7pt,
      fill: white,
      stroke: (left: 3pt + col, rest: 0.6pt + _C_BORDER),
      radius: 4pt,
      inset: 8pt,
    )[
      #grid(
        columns: (auto, 1fr, auto),
        column-gutter: 6pt,
        align: horizon,
        _pill(tag + " #" + str(i + 1), col, fill-alpha: 16%),
        text(size: 8.5pt, weight: "bold", fill: _C_SLATE)[#d.title],
        _pill(d.code, _C_SLATE, fill-alpha: 8%),
      )
      #v(3pt)
      #text(size: 7.5pt, font: "DejaVu Sans Mono", fill: _C_MUTED)[Pfad: #d.path]
      #v(4pt)
      #grid(
        columns: (1fr, 1fr),
        gutter: 6pt,
        block(width: 100%, fill: _C_AGG.transparentize(93%), stroke: 0.5pt + _C_AGG.transparentize(50%), radius: 3pt, inset: 5pt)[
          #text(size: 6.5pt, weight: "bold", fill: _C_AGG)[ERWARTET (Matcher / Regel)] \
          #text(size: 7.5pt, font: "DejaVu Sans Mono", fill: _C_SLATE)[#d.expected]
        ],
        block(width: 100%, fill: _C_ERR.transparentize(93%), stroke: 0.5pt + _C_ERR.transparentize(50%), radius: 3pt, inset: 5pt)[
          #text(size: 6.5pt, weight: "bold", fill: _C_ERR)[ERHALTEN] \
          #text(size: 7.5pt, font: "DejaVu Sans Mono", fill: _C_SLATE)[#d.actual]
        ],
      )
      #v(4pt)
      #text(size: 7.5pt, fill: _C_SLATE)[
        #text(weight: "bold", fill: _C_LINK)[Herkunft (Provenance):] #d.origin \
        #text(weight: "bold", fill: _C_SCOPE)[Fix-Hinweis:] #d.fix
      ]
    ]
  }
}

// ============================================================================
// 3. PURE-TYPST VECTOR 4-CHANNEL DEPENDENCY & WCC GRAPH (`debug.graph`)
// ============================================================================

#let _arrow-head(x2, y2, cx, cy, col) = {
  let dx = (x2 - cx) / 1pt
  let dy = (y2 - cy) / 1pt
  let len = calc.sqrt(dx * dx + dy * dy)
  if len < 0.001 { return none }
  let ux = dx / len
  let uy = dy / len
  let px = -uy
  let py = ux
  let sz = 4.5
  let hw = 2.4
  let b1 = ((x2 / 1pt - ux * sz + px * hw) * 1pt, (y2 / 1pt - uy * sz + py * hw) * 1pt)
  let b2 = ((x2 / 1pt - ux * sz - px * hw) * 1pt, (y2 / 1pt - uy * sz - py * hw) * 1pt)
  place(top + left, polygon(fill: col, stroke: none, (x2, y2), b1, b2))
}

#let _draw-edge(ax, ay, bx, by, curve-off, col, dashed: false, label: none, stroke-w: 1pt) = {
  let mx = (ax + bx) / 2
  let my = (ay + by) / 2
  let dx = (bx - ax) / 1pt
  let dy = (by - ay) / 1pt
  let dist = calc.max(1.0, calc.sqrt(dx * dx + dy * dy))
  let nx = -dy / dist
  let ny = dx / dist
  let cx = mx + nx * curve-off
  let cy = my + ny * curve-off

  place(top + left, curve(
    stroke: (paint: col, thickness: stroke-w, dash: if dashed { "densely-dashed" } else { none }),
    curve.move((ax, ay)),
    curve.quad((cx, cy), (bx, by)),
  ))
  _arrow-head(bx, by, cx, cy, col)

  if label != none and label.len() > 0 {
    let lx = 0.25 * ax + 0.5 * cx + 0.25 * bx
    let ly = 0.25 * ay + 0.5 * cy + 0.25 * by
    let short = if label.len() > 18 { label.slice(0, 16) + ".." } else { label }
    place(top + left, dx: lx - 24pt, dy: ly - 5.5pt, box(
      fill: white.transparentize(10%),
      stroke: 0.4pt + col.transparentize(45%),
      radius: 2pt,
      inset: (x: 2.5pt, y: 1pt),
      text(size: 6pt, fill: col)[#short],
    ))
  }
}

/// Pure-Typst Schema-Level 4-Channel Architecture Graph (always crystal clear, even for 1000+ motifs!)
#let _schema-graph(trace, channels: ("scope", "agg", "link", "post")) = {
  let nodes = trace.nodes
  let counts = (:)
  let depths = (:)
  let errs = (:)
  let warns = (:)
  let has-only = (:)
  let has-post = (:)

  for uid in trace.order-uids {
    let nd = nodes.at(uid)
    let k = nd.at("display-kind", default: if nd.kind == none { "motif" } else { nd.kind })
    counts.insert(k, counts.at(k, default: 0) + 1)
    let d0 = depths.at(k, default: -1)
    if nd.depth > d0 { depths.insert(k, nd.depth) }
    let ds = trace.diags-by-uid.at(uid, default: ())
    let ec = ds.filter(x => x.severity == "error").len()
    let wc = ds.filter(x => x.severity == "warning").len()
    errs.insert(k, errs.at(k, default: 0) + ec)
    warns.insert(k, warns.at(k, default: 0) + wc)
    if trace.states.at(uid).has-only { has-only.insert(k, true) }
    if trace.states.at(uid).post-vals.len() > 0 { has-post.insert(k, true) }
  }

  let kinds = counts.keys()
  if kinds.len() == 0 { return text(size: 8pt, fill: _C_MUTED)[Keine Schemas im Dokument.] }

  let max-d = depths.values().fold(0, calc.max)
  let layers = ()
  for d in range(max-d + 1) {
    let row = kinds.filter(k => depths.at(k) == d)
    if row.len() > 0 { layers.push(row) }
  }

  let canvas-w = 500pt
  let node-w = 98pt
  let node-h = 34pt
  let layer-h = 98pt
  let canvas-h = calc.max(120pt, layers.len() * layer-h + 28pt)

  let coords = (:)
  for (li, row) in layers.enumerate() {
    let cnt = row.len()
    let step = canvas-w / cnt
    let y = 16pt + li * layer-h
    for (ci, k) in row.enumerate() {
      let x = step * ci + (step - node-w) / 2
      coords.insert(k, (x: x, y: y, cx: x + node-w / 2, cy: y + node-h / 2))
    }
  }

  // Deduplicate schema-level edges per `(from-display-kind, to-display-kind, ch)` & filter channels
  let dedup = (:)
  for e in trace.edges {
    if e.ch not in channels { continue }
    if e.from not in nodes or e.to not in nodes { continue }
    let fn = nodes.at(e.from)
    let tn = nodes.at(e.to)
    let fk = fn.at("display-kind", default: if fn.kind == none { "motif" } else { fn.kind })
    let tk = tn.at("display-kind", default: if tn.kind == none { "motif" } else { tn.kind })
    let ek = fk + "|" + tk + "|" + e.ch
    if ek not in dedup {
      dedup.insert(ek, (from: fk, to: tk, ch: e.ch, label: e.label))
    }
  }

  // Pre-compute edge curves AND 2D collision-free label positions (no overlapping edge pills!)
  let placed = ()
  // Reserve node boxes so edge labels also avoid sitting on top of schema nodes!
  for (_, c) in coords {
    placed.push((x: c.x - 4pt, y: c.y - 3pt, w: node-w + 8pt, h: node-h + 6pt))
  }

  let find-free-pos(boxes, cand-pts, lw, lh, min-x, max-x, min-y, max-y) = {
    for (px, py) in cand-pts {
      let x0 = calc.max(min-x, calc.min(max-x - lw, px - lw / 2))
      let y0 = calc.max(min-y, calc.min(max-y - lh, py - lh / 2))
      let hits = false
      for p in boxes {
        if x0 < p.x + p.w + 3pt and x0 + lw + 3pt > p.x and y0 < p.y + p.h + 2.5pt and y0 + lh + 2.5pt > p.y {
          hits = true
          break
        }
      }
      if not hits { return (x0, y0) }
    }
    let (fx, fy) = cand-pts.at(0)
    (calc.max(min-x, calc.min(max-x - lw, fx - lw / 2)), calc.max(min-y, calc.min(max-y - lh, fy - lh / 2)))
  }

  let edge-items = ()
  for (_, e) in dedup {
    let a = coords.at(e.from, default: none)
    let b = coords.at(e.to, default: none)
    if a == none or b == none { continue }
    let col = if e.ch == "scope" { _C_SCOPE } else if e.ch == "agg" { _C_AGG } else if e.ch == "link" { _C_LINK } else { _C_POST }
    let raw-lbl = if e.ch == "post" { "↷ " + e.label } else if e.from == e.to { "⇄ " + e.label } else { e.label }
    let short = if raw-lbl.len() > 16 { raw-lbl.slice(0, 14) + ".." } else { raw-lbl }
    let lw = calc.max(28pt, short.len() * 4.1pt + 10pt)
    let lh = 12pt

    if e.from == e.to {
      let sx = a.x + node-w
      let sy = a.cy - 8pt
      let ex = a.x + node-w
      let ey = a.cy + 8pt
      let lx = sx + 22pt
      let ly = a.cy - 5.5pt
      placed.push((x: lx, y: ly, w: lw, h: lh))
      edge-items.push((kind: "self", sx: sx, sy: sy, ex: ex, ey: ey, lx: lx, ly: ly, col: col, dashed: false, text: short))
    } else if a.cy == b.cy {
      let span-dist = calc.abs((b.cx - a.cx) / 1pt)
      let bow = calc.min(54pt, 22pt + span-dist * 0.11pt)
      let sy = a.y + node-h
      let ey = b.y + node-h
      let sx = a.cx + (if a.cx < b.cx { 18pt } else { -18pt })
      let ex = b.cx + (if a.cx < b.cx { -6pt } else { 6pt })
      let mx = (sx + ex) / 2
      let cy = sy + bow
      let bez(t) = {
        let u = 1.0 - t
        (u * u * sx + 2 * u * t * mx + t * t * ex, u * u * sy + 2 * u * t * cy + t * t * ey)
      }
      let cands = (
        bez(0.68), bez(0.50), bez(0.32), bez(0.78), bez(0.22),
        (bez(0.68).at(0), bez(0.68).at(1) + 13pt),
        (bez(0.50).at(0), bez(0.50).at(1) + 13pt),
        (bez(0.50).at(0), bez(0.50).at(1) - 13pt),
      )
      let (lx, ly) = find-free-pos(placed, cands, lw, lh, 4pt, canvas-w - 4pt, 4pt, canvas-h - 4pt)
      placed.push((x: lx, y: ly, w: lw, h: lh))
      edge-items.push((kind: "quad", sx: sx, sy: sy, cx: mx, cy: cy, ex: ex, ey: ey, lx: lx, ly: ly, col: col, dashed: e.ch == "post", text: short))
    } else {
      let off = if e.ch == "scope" { -22pt } else if e.ch == "agg" { 22pt } else if e.ch == "post" { -30pt } else { 16pt }
      let sy = if a.cy < b.cy { a.y + node-h } else { a.y }
      let ey = if a.cy < b.cy { b.y } else { b.y + node-h }
      let fan-a = calc.max(-30pt, calc.min(30pt, (b.cx - a.cx) * 0.14))
      let fan-b = calc.max(-30pt, calc.min(30pt, (a.cx - b.cx) * 0.14))
      let ch-bias = if e.ch == "scope" { -10pt } else if e.ch == "agg" { 10pt } else { 0pt }
      let sx = a.cx + calc.max(-36pt, calc.min(36pt, fan-a + ch-bias))
      let ex = b.cx + calc.max(-36pt, calc.min(36pt, fan-b + ch-bias))
      let mx = (sx + ex) / 2
      let my = (sy + ey) / 2
      let dx = (ex - sx) / 1pt
      let dy = (ey - sy) / 1pt
      let dist = calc.max(1.0, calc.sqrt(dx * dx + dy * dy))
      let cx = mx + (-dy / dist) * off
      let cy = my + (dx / dist) * off
      let bez(t) = {
        let u = 1.0 - t
        (u * u * sx + 2 * u * t * cx + t * t * ex, u * u * sy + 2 * u * t * cy + t * t * ey)
      }
      let p50 = bez(0.50)
      let p35 = bez(0.35)
      let p65 = bez(0.65)
      let cands = (
        p50, p35, p65, bez(0.24), bez(0.76),
        (p50.at(0), p50.at(1) - 13pt), (p50.at(0), p50.at(1) + 13pt),
        (p35.at(0), p35.at(1) - 13pt), (p35.at(0), p35.at(1) + 13pt),
        (p65.at(0), p65.at(1) - 13pt), (p65.at(0), p65.at(1) + 13pt),
        (p50.at(0) - 34pt, p50.at(1)), (p50.at(0) + 34pt, p50.at(1)),
        (p50.at(0) - 34pt, p50.at(1) - 14pt), (p50.at(0) + 34pt, p50.at(1) + 14pt),
        (p50.at(0), p50.at(1) - 26pt), (p50.at(0), p50.at(1) + 26pt),
      )
      let (lx, ly) = find-free-pos(placed, cands, lw, lh, 4pt, canvas-w - 4pt, 4pt, canvas-h - 4pt)
      placed.push((x: lx, y: ly, w: lw, h: lh))
      edge-items.push((kind: "quad", sx: sx, sy: sy, cx: cx, cy: cy, ex: ex, ey: ey, lx: lx, ly: ly, col: col, dashed: e.ch == "post", text: short))
    }
  }

  block(width: canvas-w, height: canvas-h, fill: _C_BG, stroke: 0.6pt + _C_BORDER, radius: 6pt, clip: true)[
    // 1. Curves & arrowheads underneath
    #for ei in edge-items {
      if ei.kind == "self" {
        place(top + left, curve(
          stroke: 1.2pt + ei.col,
          curve.move((ei.sx, ei.sy)),
          curve.cubic((ei.sx + 34pt, ei.sy - 16pt), (ei.ex + 34pt, ei.ey + 16pt), (ei.ex, ei.ey)),
        ))
        _arrow-head(ei.ex, ei.ey, ei.ex + 14pt, ei.ey + 7pt, ei.col)
      } else {
        place(top + left, curve(
          stroke: (paint: ei.col, thickness: 1.05pt, dash: if ei.dashed { "densely-dashed" } else { none }),
          curve.move((ei.sx, ei.sy)),
          curve.quad((ei.cx, ei.cy), (ei.ex, ei.ey)),
        ))
        _arrow-head(ei.ex, ei.ey, ei.cx, ei.cy, ei.col)
      }
    }

    // 2. Collision-free edge labels above curves
    #for ei in edge-items {
      place(top + left, dx: ei.lx, dy: ei.ly, box(
        fill: white.transparentize(6%),
        stroke: 0.45pt + ei.col.transparentize(40%),
        radius: 2pt,
        inset: (x: 2.5pt, y: 1pt),
        text(size: 5.8pt, weight: if ei.kind == "self" or ei.at("dashed", default: false) { "bold" } else { "regular" }, fill: ei.col)[#ei.text],
      ))
    }

    // 3. Schema boxes on top
    #for k in kinds {
      let c = coords.at(k)
      let ec = errs.at(k, default: 0)
      let wc = warns.at(k, default: 0)
      let st = if ec > 0 { "error" } else if wc > 0 { "warning" } else { "ok" }
      let col = _kind-color(k, st)
      let sub = "×" + str(counts.at(k)) + (if ec > 0 { " · ✗" + str(ec) } else if wc > 0 { " · ! " + str(wc) } else { " · ✓" }) + (if has-only.at(k, default: false) { " · FW" } else { "" }) + (if has-post.at(k, default: false) { " · ↷" } else { "" })
      place(top + left, dx: c.x, dy: c.y, box(
        width: node-w, height: node-h,
        fill: white,
        stroke: (if ec > 0 { 1.4pt } else { 1pt }) + col,
        radius: 5pt,
        inset: (x: 4pt, y: 3pt),
      )[
        #align(center + horizon)[
          #text(size: 7.5pt, weight: "bold", fill: _C_SLATE)[#k] \
          #text(size: 6.5pt, fill: col)[#sub]
        ]
      ])
    }
  ]
}

/// Pure-Typst WCC & Cycle Topology Graph (visualizes every Weakly Connected Component!)
#let _wcc-graph(trace) = {
  if trace.wccs.len() == 0 { return none }
  v(8pt)
  text(size: 9.5pt, weight: "bold", fill: _C_SLATE)[WCC-Partitionierung & Laterale Link-Cluster (`pre.link`)]
  v(4pt)
  let nodes = trace.nodes

  for (wi, w) in trace.wccs.enumerate() {
    let col = if w.cyclic { _C_ERR } else { _C_LINK }
    let title = "WCC #" + str(wi + 1) + " in `" + w.owner-label + "` · " + str(w.members.len()) + " Knoten · " + (if w.cyclic { "! ZYKLUS (lokaler Fixpunkt!)" } else { "✓ Azyklisch (1-Pass Kahn-Reihenfolge)" })
    let mems = w.at("ordered-uids", default: w.members)
    let shown = mems.slice(0, calc.min(8, mems.len()))
    let n = shown.len()
    let canvas-w = 500pt
    let box-w = calc.min(96pt, (canvas-w - 28pt) / calc.max(1, n) - 10pt)
    let box-h = 30pt
    let canvas-h = 92pt
    let step = (canvas-w - 20pt) / calc.max(1, n)

    let pos = (:)
    for (i, uid) in shown.enumerate() {
      let x = 10pt + i * step + (step - box-w) / 2
      pos.insert(uid, (x: x, y: 36pt, cx: x + box-w / 2, cy: 36pt + box-h / 2))
    }

    block(width: canvas-w, height: canvas-h, below: 7pt, fill: col.transparentize(95%), stroke: (paint: col, thickness: 0.9pt, dash: "dashed"), radius: 5pt)[
      #place(top + left, dx: 8pt, dy: 5pt, text(size: 7.5pt, weight: "bold", fill: col)[#title])

      // Lateral edges inside this WCC (cleanly routed above for forward, below for backward/cycle!)
      #for e in trace.edges {
        if e.ch != "link" { continue }
        if e.from not in pos or e.to not in pos { continue }
        let a = pos.at(e.from)
        let b = pos.at(e.to)
        let is-cyc = w.cyclic and e.from in w.ring and e.to in w.ring
        let ecol = if is-cyc { _C_ERR } else { _C_LINK }
        let go-right = a.cx < b.cx
        let sy = if go-right { a.y } else { a.y + box-h }
        let ey = if go-right { b.y } else { b.y + box-h }
        let mx = (a.cx + b.cx) / 2
        let cy = if go-right { a.y - 16pt } else { a.y + box-h + 18pt }
        place(top + left, curve(
          stroke: (paint: ecol, thickness: if is-cyc { 1.4pt } else { 1.1pt }),
          curve.move((a.cx, sy)),
          curve.quad((mx, cy), (b.cx, ey)),
        ))
        _arrow-head(b.cx, ey, mx, cy, ecol)
        let lx = mx
        let ly = if go-right { a.y - 14pt } else { a.y + box-h + 8pt }
        place(top + left, dx: lx - 24pt, dy: ly - 4pt, box(
          fill: white, stroke: 0.4pt + ecol, radius: 2pt, inset: (x: 2.5pt, y: 0.8pt),
          text(size: 5.8pt, weight: "bold", fill: ecol)[#(if is-cyc { "Zyklus" } else { e.label })],
        ))
      }

      // Member boxes
      #for (i, uid) in shown.enumerate() {
        let p = pos.at(uid)
        let nd = nodes.at(uid)
        let in-ring = w.cyclic and uid in w.ring
        let bcol = if in-ring { _C_ERR } else { _C_LINK }
        place(top + left, dx: p.x, dy: p.y, box(
          width: box-w, height: box-h, fill: white, stroke: (if in-ring { 1.3pt } else { 0.9pt }) + bcol, radius: 4pt, inset: 2pt,
        )[
          #align(center + horizon)[
            #text(size: 7pt, weight: "bold", fill: _C_SLATE)[#nd.label] \
            #text(size: 6pt, fill: bcol)[#(if in-ring { "Zyklus" } else { "Kahn #" + str(i + 1) })]
          ]
        ])
      }
      #if mems.len() > shown.len() {
        place(bottom + right, dx: -8pt, dy: -4pt, text(size: 6.5pt, fill: _C_MUTED)[+ #(mems.len() - shown.len()) weitere Knoten in dieser WCC])
      }
    ]
  }
}

#let graph(trace, channels: ("scope", "agg", "link", "post")) = {
  _section-header(
    "Logischer 4-Kanal-Datenfluss- & Abhängigkeitsgraph",
    "100% pures Typst-Vektordiagramm · Farbcodes: ↓ Scope (Blau) · ↑ Aggregate (Grün, FW = only-Firewall) · ⇄ Pre-Link/WCC (Amber) · ↷ Post (Violett)",
  )
  grid(
    columns: (auto, auto, auto, auto, auto),
    column-gutter: 8pt,
    _pill("↓ Scope (Downward)", _C_SCOPE),
    _pill("↑ Aggregate (Upward)", _C_AGG),
    _pill("⇄ Pre-Link / WCC", _C_LINK),
    _pill("↷ Post (1-Pass)", _C_POST),
    _pill("✗ Fehler / Zyklus", _C_ERR),
  )
  v(6pt)
  _schema-graph(trace, channels: channels)
  _wcc-graph(trace)
}

// ============================================================================
// 4. MOTIF TREE & 5-LAYER NODE INSPECTOR (`debug.tree`)
// ============================================================================

#let tree(trace, max-ok-siblings: 3, inspect-all: false) = {
  _section-header(
    "Motif-Baum & 5-Schichten-Dateninspektor",
    "Identische OK-Blätter werden automatisch gruppiert; fehlerhafte oder verlinkte Knoten bleiben voll ausgeklappt.",
  )

  let nodes = trace.nodes
  let states = trace.states
  let rows = ()
  let skip-run = (:)
  let hidden-counts = (:)

  for uid in trace.order-uids {
    let nd = nodes.at(uid)
    let st = states.at(uid)
    let ds = trace.diags-by-uid.at(uid, default: ())
    let is-interesting = ds.len() > 0 or st.post-vals.len() > 0 or st.links.len() > 0 or nd.child-uids.len() > 0
    if not is-interesting {
      let rk = str(nd.parent-uid) + ":" + str(nd.kind)
      let cnt = skip-run.at(rk, default: 0) + 1
      skip-run.insert(rk, cnt)
      if cnt > max-ok-siblings {
        hidden-counts.insert(rk, (count: hidden-counts.at(rk, default: (count: 0, depth: nd.depth, kind: nd.kind)).count + 1, depth: nd.depth, kind: nd.kind))
        continue
      }
    }

    let ec = ds.filter(x => x.severity == "error").len()
    let wc = ds.filter(x => x.severity == "warning").len()
    let status-pill = if ec > 0 { _pill("✗ " + str(ec) + " Err", _C_ERR) } else if wc > 0 { _pill("! " + str(wc) + " Warn", _C_LINK) } else { _pill("✓ OK", _C_AGG) }
    let flags = ()
    if nd.draws { flags.push("draw") } else { flags.push("data") }
    if st.has-only { flags.push("agg.only") }
    if st.has-fold { flags.push("fold") }
    if st.auto-chunked { flags.push("B=8") }
    if st.post-vals.len() > 0 { flags.push("post") }
    if st.links.len() > 0 { flags.push("link") }
    if nd.synthetic { flags.push("provider") }

    let indent = h(nd.depth * 10pt) + (if nd.depth > 0 { text(fill: _C_MUTED)[└ ] } else { [] })
    rows.push((
      [#indent#text(size: 7.5pt, weight: if ec > 0 { "bold" } else { "regular" }, fill: if ec > 0 { _C_ERR } else { _C_SLATE })[#nd.label]],
      text(size: 7pt, font: "DejaVu Sans Mono", fill: _C_MUTED)[#flags.join(" · ")],
      text(size: 7pt, font: "DejaVu Sans Mono", fill: _C_SLATE)[#dev._short-val(st.public)],
      status-pill,
    ))
  }
  for (_, hc) in hidden-counts {
    let indent = h(hc.depth * 10pt) + text(fill: _C_MUTED)[└ ]
    rows.push((
      [#indent#text(size: 7pt, style: "italic", fill: _C_MUTED)[... +#hc.count weitere identische OK-Blätter (#hc.kind)]],
      text(size: 7pt, fill: _C_MUTED)[eingeklappt],
      text(size: 7pt, fill: _C_MUTED)[—],
      _pill("✓ ×" + str(hc.count), _C_AGG),
    ))
  }

  table(
    columns: (1.6fr, 1fr, 1.3fr, auto),
    stroke: (x: none, y: 0.4pt + _C_BORDER),
    inset: (x: 5pt, y: 3.5pt),
    fill: (_, y) => if y == 0 { _C_BG } else { none },
    table.header(
      text(size: 7pt, weight: "bold", fill: _C_MUTED)[Motif (Hierarchie)],
      text(size: 7pt, weight: "bold", fill: _C_MUTED)[Eigenschaften],
      text(size: 7pt, weight: "bold", fill: _C_MUTED)[Public-Signal],
      text(size: 7pt, weight: "bold", fill: _C_MUTED)[Status],
    ),
    ..rows.flatten(),
  )

  // Detailed 5-layer cards for nodes with errors/warnings/post/links (or all if `inspect-all: true`)
  let filtered-uids = trace.order-uids.filter(u => {
    if inspect-all { return true }
    let ds = trace.diags-by-uid.at(u, default: ())
    let st = states.at(u)
    ds.len() > 0 or st.post-vals.len() > 0 or st.links.len() > 0
  })
  let detail-uids = filtered-uids.slice(0, calc.min(8, filtered-uids.len()))

  if detail-uids.len() > 0 {
    v(8pt)
    text(size: 9.5pt, weight: "bold", fill: _C_SLATE)[5-Schichten-Detailinspektion (inkl. Scope-Provenance)]
    v(4pt)
    for uid in detail-uids {
      let nd = nodes.at(uid)
      let st = states.at(uid)
      let ds = trace.diags-by-uid.at(uid, default: ())
      let col = if ds.any(x => x.severity == "error") { _C_ERR } else if ds.any(x => x.severity == "warning") { _C_LINK } else { _C_SCOPE }

      block(
        width: 100%, breakable: false, below: 6pt,
        fill: white, stroke: (left: 2.5pt + col, rest: 0.5pt + _C_BORDER), radius: 4pt, inset: 7pt,
      )[
        #text(size: 8.5pt, weight: "bold", fill: col)[#nd.label]
        #h(6pt)
        #text(size: 7pt, font: "DejaVu Sans Mono", fill: _C_MUTED)[#nd.path]
        #v(4pt)
        #grid(
          columns: (1fr, 1fr),
          gutter: 6pt,
          block(width: 100%, fill: _C_BG, radius: 3pt, inset: 5pt)[
            #text(size: 7pt, weight: "bold", fill: _C_SCOPE)[Scope / Context + Provenance]
            #if st.ctx-prov.len() == 0 [\ #text(size: 7pt, fill: _C_MUTED)[(leer)]] else {
              for p in st.ctx-prov.slice(0, calc.min(6, st.ctx-prov.len())) [
                \ #text(size: 6.8pt, font: "DejaVu Sans Mono")[#p.k = #p.val] #text(size: 6.5pt, fill: _C_MUTED)[← #p.origin]
              ]
            }
          ],
          block(width: 100%, fill: _C_BG, radius: 3pt, inset: 5pt)[
            #text(size: 7pt, weight: "bold", fill: _C_AGG)[Pre · Agg · Measure · Post]
            \ #text(size: 6.8pt, font: "DejaVu Sans Mono")[pre: #dev._short-val(st.pre) · links: #dev._short-val(st.links)]
            \ #text(size: 6.8pt, font: "DejaVu Sans Mono")[agg: #st.child-frames.len() Signale#(if st.has-only [ (agg.only ✓)] else [])]
            \ #text(size: 6.8pt, font: "DejaVu Sans Mono")[pub: #dev._short-val(st.public)]
            #if st.post-vals.len() > 0 [\ #text(size: 6.8pt, font: "DejaVu Sans Mono", fill: _C_POST)[post: #dev._short-val(st.post-vals)]]
          ],
        )
      ]
    }
  }
}

// ============================================================================
// 5. COMEMO & ARCHITECTURE HEALTH DASHBOARD (`debug.health`)
// ============================================================================

#let health(trace) = {
  _section-header(
    "Comemo- & Architektur-Health Dashboard",
    "Zeigt pro Schema, wo B=8-Auto-Chunking, agg.only-Firewalls, Post-Stage und WCC-Reordering greifen.",
  )
  let nodes = trace.nodes
  let states = trace.states
  let by-kind = (:)
  for uid in trace.order-uids {
    let nd = nodes.at(uid)
    let st = states.at(uid)
    let k = nd.at("display-kind", default: if nd.kind == none { "motif" } else { nd.kind })
    let rec = by-kind.at(k, default: (cnt: 0, draws: 0, data: 0, only: false, fold: false, chunked: false, post: false, links: 0))
    rec.cnt += 1
    if nd.draws { rec.draws += 1 } else { rec.data += 1 }
    if st.has-only { rec.only = true }
    if st.has-fold { rec.fold = true }
    if st.auto-chunked { rec.chunked = true }
    if st.post-vals.len() > 0 { rec.post = true }
    if st.links.len() > 0 { rec.links += 1 }
    by-kind.insert(k, rec)
  }

  table(
    columns: (1.2fr, auto, auto, auto, auto, auto, auto),
    stroke: (x: none, y: 0.4pt + _C_BORDER),
    inset: (x: 5pt, y: 4pt),
    fill: (_, y) => if y == 0 { _C_BG } else { none },
    table.header(
      text(size: 7pt, weight: "bold", fill: _C_MUTED)[Schema],
      text(size: 7pt, weight: "bold", fill: _C_MUTED)[Instanzen],
      text(size: 7pt, weight: "bold", fill: _C_MUTED)[Draw / Data],
      text(size: 7pt, weight: "bold", fill: _C_MUTED)[agg.only FW],
      text(size: 7pt, weight: "bold", fill: _C_MUTED)[B=8 / Fold],
      text(size: 7pt, weight: "bold", fill: _C_MUTED)[Post],
      text(size: 7pt, weight: "bold", fill: _C_MUTED)[Links],
    ),
    ..by-kind.pairs().map(((k, r)) => (
      text(size: 7.5pt, weight: "bold", fill: _C_SLATE)[#k],
      text(size: 7.5pt)[#r.cnt],
      text(size: 7.5pt, fill: _C_MUTED)[#r.draws / #r.data],
      if r.only { _pill("✓ Aktiv", _C_AGG) } else { text(size: 7pt, fill: _C_MUTED)[—] },
      if r.chunked or r.fold { _pill((if r.chunked { "B=8 " } else { "" }) + (if r.fold { "Fold" } else { "" }), _C_SCOPE) } else { text(size: 7pt, fill: _C_MUTED)[—] },
      if r.post { _pill("↷ 1-Pass", _C_POST) } else { text(size: 7pt, fill: _C_MUTED)[—] },
      if r.links > 0 { _pill(str(r.links) + "×", _C_LINK) } else { text(size: 7pt, fill: _C_MUTED)[0] },
    )).flatten(),
  )

  v(8pt)
  text(size: 9pt, weight: "bold", fill: _C_SLATE)[Optimierungs- & Architektur-Lints]
  v(4pt)
  if trace.lints.len() == 0 {
    block(width: 100%, fill: _C_AGG.transparentize(92%), stroke: 0.6pt + _C_AGG, radius: 4pt, inset: 7pt)[
      #text(size: 8pt, fill: _C_AGG)[✓ Keine offenen Performance-Lints — alle `agg`-Projektionen & Chunking-Pfade sehen optimal aus!]
    ]
  } else {
    for l in trace.lints {
      block(width: 100%, below: 4pt, fill: _C_LINK.transparentize(92%), stroke: (left: 2.5pt + _C_LINK, rest: 0.4pt + _C_BORDER), radius: 3pt, inset: 6pt)[
        #text(size: 7.5pt, fill: _C_SLATE)[#text(weight: "bold", fill: _C_LINK)[▸ #l.kind:] #l.message]
      ]
    }
  }
}

// ============================================================================
// 6. ALL-IN-ONE APPENDIX PAGES (`debug.report`)
// ============================================================================

/// Renders clean, standalone appendix pages inside the Typst PDF itself —
/// zero external tools or installations needed!
#let report(
  doc-or-trace,
  key: auto,
  inputs: (:),
  provider: none,
  sections: ("diagnostics", "graph", "tree", "health"),
  channels: ("scope", "agg", "link", "post"),
  page-break: true,
) = {
  let trace = if type(doc-or-trace) == dictionary and "order-uids" in doc-or-trace {
    doc-or-trace
  } else {
    dev.evaluate(doc-or-trace, key: key, inputs: inputs, provider: provider, check: (on-error: "collect"), xray: "none")
  }

  let render-pages = {
    set page(
      paper: "a4",
      margin: (x: 16mm, y: 15mm),
      foreground: none,
      background: none,
      header: align(right, text(size: 7pt, fill: _C_MUTED)[Loom v3 · Pure-Typst Dev Inspector]),
      footer: context align(right, text(size: 7pt, fill: _C_MUTED)[Dev Report · Seite #here().page()]),
    )
    set text(size: 8.5pt)
    for (idx, sec) in sections.enumerate() {
      if idx > 0 { pagebreak(weak: true) }
      if sec == "diagnostics" { diagnostics(trace) }
      else if sec == "graph"  { graph(trace, channels: channels) }
      else if sec == "tree"   { tree(trace) }
      else if sec == "health" { health(trace) }
      else { panic("debug.report: unknown section `" + repr(sec) + "`") }
    }
  }

  if page-break {
    pagebreak(weak: true)
    render-pages
  } else {
    render-pages
  }
}
