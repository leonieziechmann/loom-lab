// ==============================================================================
//  invoice-pro-turbo · Pass-2 Consolidated Ultra-Fast Core (ZERO extra imports!)
// ==============================================================================
// Combines data, German locale, financial math, flattened inlined `item`/`bundle`
// motifs, and clean table + B=8 chunked layout renderers in ONE file so Typst
// parses only 3–4 total files instead of 91 (or 22 in Pass 1)!
// Applies ALL LEARNINGS.md Befunde:
//   - Befund 1, 2, 9, 11: `metadata`-boxed `locale`, `theme`, `item`, `col-spec`
//   - Befund 3, 4, 17: Flattened call-depth (`Route::within`), 0 `Func::with`, 0 `mutator`
//   - Befund 17: `Tracked<dyn World>` minimal file graph (4 files total!)
//   - Befund 20, 22: 1-Pass `post.one`, B=8 data & layout chunking, text-edit firewall!

#import "engine-slim.typ": apply, empty-agg, empty-post, empty-scope, loom-key, weave

// ----------------------------------------------------------------------------
// 1. FAST COERCION, UNITS, TAX & GERMAN FORMATTERS (0 `Func::with`, 0 regex!)
// ----------------------------------------------------------------------------

#let _to-dec(v) = {
  let t = type(v)
  if t == decimal { v }
  else if t == int { decimal(v) }
  else if t == float {
    if v == 0.0 { decimal("0") } else {
      let r = calc.round(decimal(v), digits: 15)
      let s = str(r)
      if s.contains(".") { decimal(s.trim("0", at: end, repeat: true)) } else { r }
    }
  }
  else if t == str { decimal(v) }
  else { v }
}

#let date(day, month, year) = datetime(year: year, month: month, day: day)

#let unit = (
  piece: "piece", pieces: "piece", pc: "piece", pcs: "piece", stk: "piece",
  flat: "lump-sum", lump-sum: "lump-sum", pauschal: "lump-sum", ls: "lump-sum",
  hour: "hour", hours: "hour", h: "hour", hr: "hour", hrs: "hour",
  day: "day", days: "day", d: "day",
  month: "month", months: "month", mo: "month",
  year: "year", years: "year", y: "year", yr: "year",
  kg: "kilogram", g: "gram", m: "metre", l: "litre",
)

#let _group-int(s) = {
  let n = s.len()
  if n <= 3 { return s }
  if n <= 6 { return s.slice(0, n - 3) + "." + s.slice(n - 3) }
  let parts = ()
  let i = n
  while i > 3 { parts.push(s.slice(i - 3, i)); i -= 3 }
  parts.push(s.slice(0, i))
  parts.rev().join(".")
}

#let _fmt-num(num, pad2, acc) = {
  let rounded = calc.round(num, digits: acc)
  let neg = rounded < 0
  let s = str(calc.abs(rounded))
  let dot = s.position(".")
  let ip = if dot == none { s } else { s.slice(0, dot) }
  let fp = if dot == none { "" } else { s.slice(dot + 1) }
  if pad2 and acc > 0 {
    let fl = fp.len()
    if fl < acc { fp += "0" * (acc - fl) }
  }
  let out = _group-int(ip)
  if fp.len() > 0 { out += "," + fp }
  if neg { "-" + out } else { out }
}

#let _fmt-eur(x) = _fmt-num(x, true, 2) + "€"
#let _fmt-eur-fine(x) = {
  let r2 = calc.round(x, digits: 2)
  let r4 = calc.round(x, digits: 4)
  if r2 == r4 { _fmt-num(r2, true, 2) + "€" } else { _fmt-num(r4, true, 4) + "€" }
}
#let _fmt-pct(x) = str(calc.round(float(x) * 100, digits: 1)).replace(".", ",") + "%"
#let _fmt-date(x) = {
  if type(x) == array {
    x.first().display("[day].[month].[year]") + " " + sym.dash.em + " " + x.last().display("[day].[month].[year]")
  } else if type(x) == datetime {
    x.display("[day].[month].[year]")
  }
}

#let _TAX_19 = (rate: decimal("0.19"), category: "S", grounds: none)
#let _TAX_7  = (rate: decimal("0.07"), category: "S", grounds: none)
#let _TAX_0  = (rate: decimal("0"), category: "Z", grounds: none)
#let _TAX_SB = (rate: decimal("0"), category: "O", grounds: "Gemäß § 19 UStG wird keine Umsatzsteuer berechnet.")

#let _infer-tax-de(r) = if r == 19% { _TAX_19 } else if r == 7% { _TAX_7 } else { panic("Unsupported DE tax: " + repr(r)) }

#let _DE_UNITS = (
  piece: "Stück", "set": "Satz", pair: "Paar", "lump-sum": "Pauschale",
  hour: "Stunde", day: "Tag", month: "Monat", year: "Jahr",
  kilogram: "Kilogramm", gram: "Gramm", metre: "Meter", litre: "Liter",
)

#let _DE_STRINGS = (
  invoice: "Rechnung",
  tax-number: "Steuernummer",
  vat-id: "USt-IdNr.",
  position: "Pos",
  description: "Beschreibung",
  quantity: "Menge",
  unit-price: "Einzelpreis",
  total: "Gesamt",
  vat: "MwSt.",
  net: "netto",
  gross: "brutto",
  discount: "Rabatt",
  surcharge: "Zuschlag",
  subtotal: "Zwischensumme",
  sum: "Summe",
  vat-tax: "Mehrwertsteuer",
  including: "inkl.",
  excluding: "zzgl.",
  closing: "Mit freundlichen Grüßen",
)

#let de-de-box = metadata((
  lang: "de",
  region: "de",
  units: _DE_UNITS,
  strings: _DE_STRINGS,
  default-vat: _TAX_19,
  small-biz-tax: _TAX_SB,
  infer-tax: _infer-tax-de,
))

#let locale = (de-de: de-de-box)

// ----------------------------------------------------------------------------
// 2. PURE MEMOIZED FINANCIAL ENGINE & PER-ITEM FORMATTER
// ----------------------------------------------------------------------------

#let _apply-mod(is-net, groups, base-total, mod) = {
  let eff = mod.amount
  let needs-adj = (is-net and mod.is-gross) or (not is-net and not mod.is-gross)
  if mod.type == "absolute" and needs-adj {
    let s-net = decimal("0")
    let s-gross = decimal("0")
    if is-net {
      for (_, g) in groups { s-net += g.total; s-gross += g.total * (1 + g.tax.rate) }
      eff = if s-gross > 0 { calc.round(eff * (s-net / s-gross), digits: 2) } else { decimal("0") }
    } else {
      for (_, g) in groups { s-net += g.total / (1 + g.tax.rate); s-gross += g.total }
      eff = if s-net > 0 { calc.round(eff * (s-gross / s-net), digits: 2) } else { decimal("0") }
    }
  }
  let mod-total = decimal("0")
  let split = (:)
  if mod.type == "relative" {
    for (k, g) in groups {
      let gm = calc.round(g.total * eff, digits: 2)
      mod-total += gm
      split.insert(k, gm)
    }
  } else {
    if base-total <= 0 { return none }
    let left = eff
    let max-k = none
    let max-t = decimal("0")
    for (k, g) in groups {
      let gt = g.total
      let gm = calc.round(eff * (gt / base-total), digits: 2)
      split.insert(k, gm)
      if calc.abs(gt) > calc.abs(max-t) { max-k = k; max-t = gt }
      mod-total += gm
      left -= gm
    }
    if calc.abs(left) > 0 and max-k != none {
      split.at(max-k) += left
      mod-total += left
    }
  }
  (name: mod.name, type: mod.type, display: eff, absolute: mod-total, split: split)
}

/// Pure `comemo`-cached financial calculator (TEXT-EDIT FIREWALL: zero item names/descs!).
#let _compute-financials(moneys, modifiers, tax-mode) = {
  let groups = (:)
  let base-total = decimal("0")
  for m in moneys {
    let tk = m.tk
    let t = m.total
    base-total += t
    if tk in groups { groups.at(tk).total += t } else { groups.insert(tk, (tax: m.tax, total: t)) }
  }

  let is-net = tax-mode == "exclusive"
  let mod-by-tax = (:)
  for k in groups.keys() { mod-by-tax.insert(k, decimal("0")) }

  let discounts = ()
  let surcharges = ()
  for mod in modifiers {
    let am = _apply-mod(is-net, groups, base-total, mod)
    if am == none { continue }
    let is-pct = am.type == "relative"
    let rec = (
      name: am.name,
      is-percent: is-pct,
      display: if is-pct { _fmt-pct(calc.abs(am.display)) } else { _fmt-eur(calc.abs(am.display)) },
      absolute: _fmt-eur(calc.abs(am.absolute)),
    )
    if am.absolute < 0 { discounts.push(rec) } else { surcharges.push(rec) }
    for (k, v) in am.split { mod-by-tax.at(k) += v }
  }

  let net-total = decimal("0")
  let gross-total = decimal("0")
  let unmod-net = decimal("0")
  let unmod-gross = decimal("0")
  let taxes = ()

  for (k, g) in groups {
    let ugt = g.total
    let gt = ugt + mod-by-tax.at(k)
    let rate = g.tax.rate
    let tax-amt = decimal("0")
    if is-net {
      tax-amt = calc.round(gt * rate, digits: 2)
      net-total += gt
      gross-total += gt + tax-amt
      unmod-net += ugt
      unmod-gross += ugt + calc.round(ugt * rate, digits: 2)
    } else {
      let net = calc.round(gt / (1 + rate), digits: 2)
      tax-amt = gt - net
      net-total += net
      gross-total += gt
      unmod-net += calc.round(ugt / (1 + rate), digits: 2)
      unmod-gross += ugt
    }
    taxes.push((rate-raw: _fmt-pct(rate), category: g.tax.category, amount: _fmt-eur(tax-amt)))
  }

  (
    total: (net: net-total, gross: gross-total),
    formated-total: (net: _fmt-eur(net-total), gross: _fmt-eur(gross-total)),
    unmodified-total: (net: _fmt-eur(unmod-net), gross: _fmt-eur(unmod-gross)),
    taxes: taxes,
    discounts: discounts,
    surcharges: surcharges,
  )
}

/// Pure `comemo`-cached per-item formatter (O(1) `HashLock` hit on N-1 untouched items!).
#let _format-item(item-box) = {
  let it = item-box.value
  let fds = ()
  for d in it.discounts {
    let is-pct = d.type == "relative"
    fds.push((name: d.name, is-percent: is-pct, display: if is-pct { _fmt-pct(calc.abs(d.display)) } else { _fmt-eur(calc.abs(d.display)) }, absolute: _fmt-eur(calc.abs(d.absolute))))
  }
  let fss = ()
  for s in it.surcharges {
    let is-pct = s.type == "relative"
    fss.push((name: s.name, is-percent: is-pct, display: if is-pct { _fmt-pct(calc.abs(s.display)) } else { _fmt-eur(calc.abs(s.display)) }, absolute: _fmt-eur(calc.abs(s.absolute))))
  }
  metadata((
    name: it.name,
    has-desc: it.desc != none,
    desc: it.desc,
    has-date: it.date != none,
    date: if it.date != none { _fmt-date(it.date) } else { none },
    qty: _fmt-num(it.qty, false, 4),
    unit: it.unit-disp,
    price: _fmt-eur-fine(it.price),
    total: _fmt-eur(it.total),
    unmod-total: _fmt-eur(it.unmod-total),
    tax-rate: _fmt-pct(it.tax.rate),
    tax-cat: it.tax.category,
    has-mods: fds.len() > 0 or fss.len() > 0,
    discounts: fds,
    surcharges: fss,
  ))
}

// ----------------------------------------------------------------------------
// 3. SHARED RENDERERS: TOTALS, CLEAN NATIVE `table` & B=8 CHUNKED LAYOUT ROWS
// ----------------------------------------------------------------------------

#let _C_EVEN = rgb("e2e8f0")
#let _C_SUB  = luma(80)
#let _C_DESC = luma(100)
#let _C_DISC = rgb("b22222")
#let _C_SUR  = rgb("333333")
#let _C_VAT  = rgb("475569")

#let render-totals(view, loc-box) = {
  let st = loc-box.value.strings
  let is-net = view.tax-mode == "exclusive"
  let has-mods = view.discounts.len() > 0 or view.surcharges.len() > 0
  let rows = ()
  let sub-lbl = if is-net { [#st.sum (#st.net):] } else { [#st.sum (#st.gross):] }
  let sub-val = if is-net { view.unmodified-total.net } else { view.unmodified-total.gross }

  if is-net {
    rows.push(sub-lbl); rows.push(sub-val)
    for d in view.discounts {
      rows.push(text(fill: _C_DISC, size: 0.85em)[#st.discount: #d.name])
      rows.push(text(fill: _C_DISC)[#if d.is-percent [(− #d.display) #h(0.5em)]− #d.absolute])
    }
    for s in view.surcharges {
      rows.push(text(fill: _C_SUR, size: 0.85em)[#st.surcharge: #s.name])
      rows.push(text(fill: _C_SUR)[#if s.is-percent [(+ #s.display) #h(0.5em)]+ #s.absolute])
    }
    if has-mods {
      rows.push(text(weight: "bold")[#st.total #st.net:])
      rows.push(text(weight: "bold", view.total.net))
    }
    rows.push(grid.hline(stroke: 0.5pt))
    for t in view.taxes {
      rows.push(text(fill: _C_VAT)[#st.excluding #st.vat-tax #t.rate-raw (#t.category):])
      rows.push(t.amount)
    }
    rows.push(grid.hline(stroke: 2pt))
    rows.push(text(weight: "bold", size: 1.2em)[#st.total:])
    rows.push(text(weight: "bold", size: 1.2em, view.total.gross))
    rows.push(grid.hline(stroke: 2pt))
  } else {
    if has-mods { rows.push(sub-lbl); rows.push(sub-val) }
    for d in view.discounts {
      rows.push(text(fill: _C_DISC, size: 0.85em)[#st.discount: #d.name])
      rows.push(text(fill: _C_DISC)[#if d.is-percent [(− #d.display) #h(0.5em)]− #d.absolute])
    }
    for s in view.surcharges {
      rows.push(text(fill: _C_SUR, size: 0.85em)[#st.surcharge: #s.name])
      rows.push(text(fill: _C_SUR)[#if s.is-percent [(+ #s.display) #h(0.5em)]+ #s.absolute])
    }
    rows.push(grid.hline(stroke: 2pt))
    rows.push(text(weight: "bold", size: 1.2em)[#st.total:])
    rows.push(text(weight: "bold", size: 1.2em, view.total.gross))
    rows.push(grid.hline(stroke: 2pt))
    for t in view.taxes {
      rows.push(text(fill: _C_VAT)[#st.including #st.vat-tax #t.rate-raw (#t.category):])
      rows.push(t.amount)
    }
  }

  v(0.5em)
  align(right, box(width: 66%, grid(
    columns: (1fr, auto), inset: (y: 0.28em), column-gutter: 1em, align: (left, right), ..rows,
  )))
}

#let _row-cells-table(fb, idx, flags-box, st-box) = {
  let it = fb.value
  let (sp, sd, sq, su, spr, stx, sm) = flags-box.value
  let st = st-box.value
  let bg = if calc.even(idx) { _C_EVEN } else { none }

  let desc-col = {
    text(weight: "bold", it.name)
    if it.has-date and sd { linebreak(); text(size: 0.85em, style: "italic", it.date) }
    if it.has-desc { linebreak(); text(size: 0.85em, fill: _C_DESC, it.desc) }
    if it.has-mods and sm {
      for d in it.discounts { linebreak(); text(size: 0.85em, fill: _C_DISC)[↳ #st.discount: #d.name] }
      for s in it.surcharges { linebreak(); text(size: 0.85em, fill: _C_SUR)[↳ #st.surcharge: #s.name] }
      linebreak(); text(size: 0.85em, weight: "bold", st.subtotal)
    }
  }
  let total-col = if it.has-mods and sm {
    it.unmod-total
    for d in it.discounts { linebreak(); text(size: 0.85em, fill: _C_DISC)[#if d.is-percent [(− #d.display) ]− #d.absolute] }
    for s in it.surcharges { linebreak(); text(size: 0.85em, fill: _C_SUR)[#if s.is-percent [(+ #s.display) ]+ #s.absolute] }
    linebreak(); text(weight: "bold", it.total)
  } else { it.total }

  let cells = ()
  if sp { cells.push(table.cell(fill: bg, align: center, str(idx))) }
  cells.push(table.cell(fill: bg, align: left, desc-col))
  if sq { cells.push(table.cell(fill: bg, align: right, if su { [#it.qty #it.unit] } else { it.qty })) }
  if spr { cells.push(table.cell(fill: bg, align: right, it.price)) }
  if stx { cells.push(table.cell(fill: bg, align: right, [#it.tax-rate #it.tax-cat])) }
  cells.push(table.cell(fill: bg, align: right, total-col))
  cells
}

#let render-line-items-table(view, loc-box) = {
  let st = loc-box.value.strings
  let st-box = metadata(st)
  let lay = view.layout
  let is-net = view.tax-mode == "exclusive"
  let suffix = text(size: 0.8em, weight: "regular", fill: _C_SUB)[(#(if is-net { st.net } else { st.gross }))]

  let cols = (); let headers = ()
  if lay.show-pos { cols.push(auto); headers.push(table.cell(align: center, strong(st.position))) }
  cols.push(1fr); headers.push(table.cell(align: left, strong(st.description)))
  if lay.show-quantity { cols.push(auto); headers.push(table.cell(align: right, strong(st.quantity))) }
  if lay.show-unit-price { cols.push(auto); headers.push(table.cell(align: center)[*#st.unit-price*\ #suffix]) }
  if lay.show-tax-rates { cols.push(auto); headers.push(table.cell(align: center, strong(st.vat))) }
  cols.push(auto); headers.push(table.cell(align: center)[*#st.total*\ #suffix])

  let flags-box = metadata((lay.show-pos, lay.show-dates, lay.show-quantity, lay.show-units, lay.show-unit-price, lay.show-tax-rates, lay.show-modifier))
  let body-cells = ()
  let idx = 1
  for fb in view.items {
    body-cells += _row-cells-table(fb, idx, flags-box, st-box)
    idx += 1
  }

  set par(justify: false)
  set text(hyphenate: false)
  table(
    columns: cols, stroke: none, inset: (x: 0.4em, y: 0.35em),
    table.header(repeat: true, table.hline(stroke: 1pt), ..headers, table.hline(stroke: 0.5pt)),
    ..body-cells,
    table.hline(stroke: 1pt),
  )
  if lay.show-total { render-totals(view, loc-box) }
}

#let _row-block-chunked(fb, idx, col-box, flags-box, st-box) = {
  let it = fb.value
  let (cols, aligns) = col-box.value
  let (sp, sd, sq, su, spr, stx, sm) = flags-box.value
  let st = st-box.value
  let bg = if calc.even(idx) { _C_EVEN } else { none }

  let desc-col = {
    text(weight: "bold", it.name)
    if it.has-date and sd { linebreak(); text(size: 0.85em, style: "italic", it.date) }
    if it.has-desc { linebreak(); text(size: 0.85em, fill: _C_DESC, it.desc) }
    if it.has-mods and sm {
      for d in it.discounts { linebreak(); text(size: 0.85em, fill: _C_DISC)[↳ #st.discount: #d.name] }
      for s in it.surcharges { linebreak(); text(size: 0.85em, fill: _C_SUR)[↳ #st.surcharge: #s.name] }
      linebreak(); text(size: 0.85em, weight: "bold", st.subtotal)
    }
  }
  let total-col = if it.has-mods and sm {
    it.unmod-total
    for d in it.discounts { linebreak(); text(size: 0.85em, fill: _C_DISC)[#if d.is-percent [(− #d.display) ]− #d.absolute] }
    for s in it.surcharges { linebreak(); text(size: 0.85em, fill: _C_SUR)[#if s.is-percent [(+ #s.display) ]+ #s.absolute] }
    linebreak(); text(weight: "bold", it.total)
  } else { it.total }

  let cells = ()
  if sp { cells.push(str(idx)) }
  cells.push(desc-col)
  if sq { cells.push(if su { [#it.qty #it.unit] } else { it.qty }) }
  if spr { cells.push(it.price) }
  if stx { cells.push([#it.tax-rate #it.tax-cat]) }
  cells.push(total-col)

  block(
    width: 100%, breakable: false, above: 0pt, below: 0pt, fill: bg, inset: (x: 0.4em, y: 0.35em),
    grid(columns: cols, column-gutter: 0.6em, align: aligns, ..cells),
  )
}

#let _row-tree(items, start-idx, col-box, flags-box, st-box) = {
  let n = items.len()
  if n <= 8 {
    let idx = start-idx
    for fb in items { _row-block-chunked(fb, idx, col-box, flags-box, st-box); idx += 1 }
    return
  }
  let base = calc.quo(n, 8)
  let rem = calc.rem(n, 8)
  let pos = 0
  for i in range(8) {
    let sz = base + if i < rem { 1 } else { 0 }
    if sz > 0 { _row-tree(items.slice(pos, pos + sz), start-idx + pos, col-box, flags-box, st-box); pos += sz }
  }
}

#let render-line-items-chunked(view, loc-box) = {
  let st = loc-box.value.strings
  let st-box = metadata(st)
  let lay = view.layout
  let is-net = view.tax-mode == "exclusive"
  let suffix = text(size: 0.8em, weight: "regular", fill: _C_SUB)[(#(if is-net { st.net } else { st.gross }))]

  let cols = (); let aligns = (); let h-aligns = (); let headers = ()
  if lay.show-pos { cols.push(2.1em); aligns.push(center); h-aligns.push(center); headers.push(strong(st.position)) }
  cols.push(1fr); aligns.push(left); h-aligns.push(left); headers.push(strong(st.description))
  if lay.show-quantity { cols.push(5.6em); aligns.push(right); h-aligns.push(right); headers.push(strong(st.quantity)) }
  if lay.show-unit-price { cols.push(5.8em); aligns.push(right); h-aligns.push(center); headers.push([*#st.unit-price*\ #suffix]) }
  if lay.show-tax-rates { cols.push(3.6em); aligns.push(right); h-aligns.push(center); headers.push(strong(st.vat)) }
  cols.push(6.4em); aligns.push(right); h-aligns.push(center); headers.push([*#st.total*\ #suffix])

  let col-box = metadata((cols, aligns))
  let flags-box = metadata((lay.show-pos, lay.show-dates, lay.show-quantity, lay.show-units, lay.show-unit-price, lay.show-tax-rates, lay.show-modifier))

  set par(justify: false)
  set text(hyphenate: false)

  block(
    width: 100%, above: 0.4em, below: 0pt, stroke: (top: 1pt, bottom: 0.5pt), inset: (x: 0.4em, y: 0.45em),
    grid(columns: cols, column-gutter: 0.6em, align: h-aligns, ..headers),
  )
  _row-tree(view.items, 1, col-box, flags-box, st-box)
  line(length: 100%, stroke: 1pt)
  if lay.show-total { render-totals(view, loc-box) }
}

// ----------------------------------------------------------------------------
// 4. NATIVE 1-PASS-LAYOUT DIN-5008 LETTERHEAD (0 `@preview`, 1 layout iter!)
// ----------------------------------------------------------------------------

#let make-native-din5008(form: "A", font: "Liberation Sans", hole-mark: true, folding-marks: true) = (ctx, body) => {
  let subject = ctx.subject
  let sender = ctx.sender
  let recipient = ctx.recipient

  set document(title: subject, author: sender.name, date: ctx.invoice-date)
  set text(font: font, size: 10pt)
  set page(
    paper: "a4",
    margin: (left: 25mm, right: 20mm, top: 20mm, bottom: 20mm),
    // ZERO `context` blocks -> native Typst page numbering without `iter (2)`!
    numbering: (n, ..) => text(size: 8.5pt, fill: luma(110))[Seite #n],
    number-align: right,
  )

  // DIN-5008 Form-A folding marks (87mm, 192mm) & hole mark (148.5mm) on page 1 — zero `context`!
  if folding-marks {
    place(top + left, dx: -20mm, dy: 67mm, line(length: 4mm, stroke: 0.4pt + luma(140)))
    place(top + left, dx: -20mm, dy: 172mm, line(length: 4mm, stroke: 0.4pt + luma(140)))
  }
  if hole-mark {
    place(top + left, dx: -20mm, dy: 128.5mm, line(length: 6mm, stroke: 0.4pt + luma(140)))
  }

  grid(
    columns: (85mm, 1fr), column-gutter: 10mm,
    block(height: 62mm, {
      v(12mm)
      text(size: 7.5pt, fill: luma(90), underline[#sender.name-inline · #sender.address-inline, #sender.city-inline])
      v(4mm)
      [#recipient.name \ #recipient.address \ #recipient.city]
    }),
    block(height: 62mm, {
      set align(right)
      text(weight: "bold", sender.name); linebreak()
      [#sender.address]; linebreak()
      [#sender.city]
      v(6mm)
      if sender.extra.len() > 0 {
        let ex-cells = ()
        for a in sender.extra { ex-cells.push([#a.at(0):]); ex-cells.push(a.at(1)) }
        grid(columns: 2, align: (left, right), column-gutter: 0.5em, row-gutter: 0.45em, ..ex-cells)
      }
    }),
  )

  if ctx.references.len() > 0 {
    let rcells = ()
    for r in ctx.references { rcells.push([#text(size: 7.5pt, fill: luma(100), r.at(0))\ #text(size: 9pt, r.at(1))]) }
    grid(columns: (auto,) * ctx.references.len(), column-gutter: 12mm, ..rcells)
    v(6mm)
  }

  grid(
    columns: (1fr, auto),
    heading(subject),
    { if sender.city-name != none [#sender.city-name, ]; strong(_fmt-date(ctx.invoice-date)) },
  )

  set par(justify: true)
  body
}

// ----------------------------------------------------------------------------
// 5. PRE-COMPILED SCOPES, AGGS & FLATTENED ZERO-CALL-DEPTH MOTIF COMPONENTS
// ----------------------------------------------------------------------------

#let _sc(keys, puts: (), shad: ()) = {
  let w = (:)
  for k in keys { w.insert(k, true) }
  (__scope: true, self-ops: (), put-ops: puts, watch: w, shadowed: shad, raw-self: true, compiled-watch: if keys.len() == 0 { none } else { keys })
}

#let _E_AGG_BOX  = metadata(empty-agg)
#let _E_POST_BOX = metadata(empty-post)

#let _ROOT_SC = metadata(_sc(("sender", "recipient", "invoice-date", "subject", "references", "invoice-nr", "locale-box", "theme-box")))
#let _LI_SC   = metadata(_sc(("locale-box", "theme-box", "tax-mode", "tax-exempt-small-biz", "input-gross", "tax")))
#let _ITEM_SC = metadata(_sc(("locale-box", "tax-mode", "tax-exempt-small-biz", "input-gross", "tax", "description", "quantity", "base-quantity", "date", "modifier")))
#let _MOD_SC  = metadata(_sc(("locale-box", "input-gross")))
#let _PG_SC   = metadata(_sc(("locale-box",)))
#let _SIG_SC  = metadata(_sc(("sender", "locale-box")))
#let _BUN_KEYS = ("locale-box", "tax-mode", "tax", "input-gross", "description", "date")
#let _BUN_DEF_SC = metadata(_sc(_BUN_KEYS, puts: ((op: "drop", key: "quantity"), (op: "drop", key: "base-quantity"), (op: "drop", key: "modifier")), shad: ("quantity", "base-quantity", "modifier")))

#let _ROOT_AGG = metadata((__agg: true, ops: ((op: "one", kind: "line-items", into: "line-items", default: (:)),), kinds: ("line-items",)))
#let _LI_AGG   = metadata((__agg: true, ops: ((op: "many", kind: none, kinds: ("item", "bundle"), into: "entries", tagged: true), (op: "many", kind: "modifier", kinds: none, into: "modifiers", tagged: false)), kinds: ("item", "bundle", "modifier")))
#let _PG_POST  = {
  let op = (op: "one", kind: "line-items", field: "total", scope: "root", key: "one:line-items:total:root", into: "li-total", default: (net: decimal("0"), gross: decimal("0")))
  metadata((__post: true, ops: (op,), reqs: ("one:line-items:total:root": op), keys: ("one:line-items:total:root",)))
}

#let _norm-party(p, pfx) = {
  let name = p.at("name", default: "#" + pfx + ".name")
  let address = p.at("address", default: "#" + pfx + ".address")
  let city = p.at("city", default: "#" + pfx + ".city")
  let ex = p.at("extra", default: ())
  let city-name = p.at("city-name", default: none)
  if city-name == none and type(city) == str {
    let sp = city.position(" ")
    city-name = if sp != none { city.slice(sp + 1).trim() } else { city }
  }
  (
    name: name, address: address, city: city,
    name-inline: p.at("name-inline", default: name),
    address-inline: p.at("address-inline", default: address),
    city-inline: p.at("city-inline", default: city),
    city-name: city-name,
    tax-nr: p.at("tax-nr", default: none),
    vat-id: p.at("vat-id", default: none),
    extra: if type(ex) == dictionary { ex.pairs() } else if type(ex) == array { ex } else { () },
  )
}

#let root(body) = [#metadata((
  __v3: true, kind: "root", id: none, scope: _ROOT_SC, agg: _ROOT_AGG, post: _E_POST_BOX,
  measure: (_, kids) => ((total: kids.line-items.at("total", default: (:))), none),
  draw: (ctx, pub, _, body) => {
    let loc = ctx.locale-box.value
    set text(lang: loc.lang, region: loc.region)
    if sys.inputs.at("check_totals", default: "false") == "true" {
      [#metadata((net: str(pub.total.net), gross: str(pub.total.gross)))<turbo-totals>]
    }
    (ctx.theme-box.value.document)(ctx, body)
  },
  body: body,
))#loom-key]

#let line-items(input-gross: auto, tax: auto, tax-mode: auto, show-column: auto, show-total: true, body) = {
  let sc = if input-gross == auto and tax == auto and tax-mode == auto { _LI_SC } else {
    let puts = (); let shad = ()
    if input-gross != auto { puts.push((op: "put", key: "input-gross", value: input-gross)); shad.push("input-gross") }
    if tax != auto { puts.push((op: "put", key: "tax", value: tax)); shad.push("tax") }
    if tax-mode != auto { puts.push((op: "put", key: "tax-mode", value: tax-mode)); shad.push("tax-mode") }
    _sc(("locale-box", "theme-box", "tax-mode", "tax-exempt-small-biz", "input-gross", "tax"), puts: puts, shad: shad)
  }

  [#metadata((
    __v3: true, kind: "line-items", id: none, scope: sc, agg: _LI_AGG, post: _E_POST_BOX,
    measure: (ctx, kids) => {
      let t-mode = if tax-mode != auto { tax-mode } else { ctx.at("tax-mode", default: "exclusive") }
      let moneys = (); let metas = (); let boxes = ()
      for e in kids.entries {
        if e.kind == "bundle" {
          moneys += e.signal.moneys; metas += e.signal.metas; boxes += e.signal.boxes
        } else {
          moneys.push(e.signal.money); metas.push(e.signal.meta); boxes.push(e.signal.box)
        }
      }
      let fin = _compute-financials(moneys, kids.modifiers, t-mode)
      let fmt-items = ()
      for b in boxes { fmt-items.push(_format-item(b)) }

      let has-dates = false; let fq = none; let mq = false; let fu = none; let mu = false; let ft = none; let mt = false
      for m in metas {
        if m.has-date { has-dates = true }
        if fq == none { fq = m.qty } else if m.qty != fq { mq = true }
        if fu == none { fu = m.uk } else if m.uk != fu { mu = true }
        if ft == none { ft = m.tk } else if m.tk != ft { mt = true }
      }
      let sc-ov = if type(show-column) == dictionary { show-column } else { (:) }
      let lay = (
        show-pos: sc-ov.at("pos", default: true),
        show-descriptions: sc-ov.at("description", default: true),
        show-modifier: sc-ov.at("modifier", default: true),
        show-dates: if sc-ov.at("date", default: auto) == auto { has-dates } else { sc-ov.date },
        show-quantity: if sc-ov.at("quantity", default: auto) == auto { mq or mu } else { sc-ov.quantity },
        show-units: if sc-ov.at("unit", default: auto) == auto { mu or mq } else { sc-ov.unit },
        show-unit-price: if sc-ov.at("unit-price", default: auto) == auto { mq } else { sc-ov.unit-price },
        show-tax-rates: if sc-ov.at("tax-rate", default: auto) == auto { mt } else { sc-ov.tax-rate },
        show-total: show-total,
      )
      ((total: fin.total), (
        items: fmt-items, discounts: fin.discounts, surcharges: fin.surcharges,
        taxes: fin.taxes, total: fin.formated-total, unmodified-total: fin.unmodified-total,
        layout: lay, tax-mode: t-mode,
      ))
    },
    draw: (ctx, _, view, body) => {
      (ctx.theme-box.value.line-items)(view, ctx.locale-box)
      body
    },
    body: body,
  ))#loom-key]
}

/// Flattened `bundle` motif (inlined bundle math, zero extra call-depth frames!).
#let bundle(name, description: auto, quantity: auto, base-quantity: auto, unit: auto, date: auto, input-gross: auto, tax: auto, body) = {
  let q-dec = if quantity == auto { decimal("1") } else { _to-dec(quantity) }
  let bq-dec = if base-quantity == auto { decimal("1") } else { _to-dec(base-quantity) }
  let sc = if description == auto and date == auto and input-gross == auto and tax == auto { _BUN_DEF_SC } else {
    let puts = ((op: "drop", key: "quantity"), (op: "drop", key: "base-quantity"), (op: "drop", key: "modifier"))
    let shad = ("quantity", "base-quantity", "modifier")
    if description != auto { puts.push((op: "put", key: "description", value: description)); shad.push("description") }
    if date != auto { puts.push((op: "put", key: "date", value: date)); shad.push("date") }
    if input-gross != auto { puts.push((op: "put", key: "input-gross", value: input-gross)); shad.push("input-gross") }
    if tax != auto { puts.push((op: "put", key: "tax", value: tax)); shad.push("tax") }
    _sc(_BUN_KEYS, puts: puts, shad: shad)
  }

  [#metadata((
    __v3: true, kind: "bundle", id: none, scope: sc, agg: _LI_AGG, post: _E_POST_BOX,
    measure: (ctx, kids) => {
      let entries = kids.entries
      if entries.len() == 0 { return ((moneys: (), metas: (), boxes: ()), none) }
      let loc = ctx.locale-box.value
      let u-key = if unit == auto { "piece" } else { unit }
      let u-disp = if type(u-key) == str { loc.units.at(u-key, default: u-key) } else { u-key }
      let is-net = ctx.at("tax-mode", default: "exclusive") == "exclusive"

      // Flatten + group by tax in ONE pass
      let groups = (:)
      let base-total = decimal("0")
      let names-by-tax = if description == auto and ctx.at("description", default: auto) == auto { (:) } else { none }
      let flat-boxes = ()
      for e in entries {
        if e.kind == "bundle" {
          for (i, m) in e.signal.moneys.enumerate() {
            let tk = m.tk; let t = m.total; base-total += t
            if tk in groups { groups.at(tk).total += t } else { groups.insert(tk, (tax: m.tax, total: t)) }
            let b = e.signal.boxes.at(i)
            flat-boxes.push(b)
            if names-by-tax != none {
              if tk not in names-by-tax { names-by-tax.insert(tk, ()) }
              names-by-tax.at(tk).push(b.value.name)
            }
          }
        } else {
          let m = e.signal.money
          let tk = m.tk; let t = m.total; base-total += t
          if tk in groups { groups.at(tk).total += t } else { groups.insert(tk, (tax: m.tax, total: t)) }
          let b = e.signal.box
          flat-boxes.push(b)
          if names-by-tax != none {
            if tk not in names-by-tax { names-by-tax.insert(tk, ()) }
            names-by-tax.at(tk).push(b.value.name)
          }
        }
      }

      let disc-by-tax = (:); let sur-by-tax = (:)
      for k in groups.keys() { disc-by-tax.insert(k, ()); sur-by-tax.insert(k, ()) }
      for mod in kids.modifiers {
        let am = _apply-mod(is-net, groups, base-total, mod)
        if am == none { continue }
        let is-disc = am.absolute < 0
        for (k, v) in am.split {
          let rec = (name: am.name, type: am.type, display: if am.type == "relative" { am.display } else { v }, absolute: v)
          if is-disc { disc-by-tax.at(k).push(rec) } else { sur-by-tax.at(k).push(rec) }
        }
      }

      let b-date = if date != auto { date } else { ctx.at("date", default: auto) }
      if b-date == auto {
        let dts = ()
        for b in flat-boxes {
          let d = b.value.date
          if d != none { if type(d) == array { dts += d } else { dts.push(d) } }
        }
        if dts.len() == 0 { b-date = none } else { let sd = dts.sorted().dedup(); b-date = if sd.len() == 1 { sd.first() } else { (sd.first(), sd.last()) } }
      }

      let multi = groups.len() > 1
      let q-mult = q-dec / bq-dec
      let out-m = (); let out-mt = (); let out-b = ()
      let fixed-desc = if description != auto { description } else { ctx.at("description", default: none) }

      for (tk, g) in groups {
        let ds = disc-by-tax.at(tk); let ss = sur-by-tax.at(tk)
        let msum = decimal("0")
        for d in ds { msum += d.absolute }
        for s in ss { msum += s.absolute }
        let bp = calc.round(g.total, digits: 4)
        let bt = calc.round(bp * q-mult, digits: 2)
        let ft = bt + msum
        let vn = if multi { [#name (#(str(calc.round(g.tax.rate * 100)))% #g.tax.category)] } else { name }
        let vd = if names-by-tax != none {
          let ns = names-by-tax.at(tk, default: ())
          if ns.len() == 0 { none } else { ns.join(", ", last: " and ") }
        } else { fixed-desc }

        out-m.push((total: ft, tk: tk, tax: g.tax))
        out-mt.push((has-date: b-date != none, qty: q-dec, uk: u-key, tk: tk))
        out-b.push(metadata((
          name: vn, desc: vd, date: b-date, qty: q-dec, unit-disp: u-disp,
          price: bp, total: ft, unmod-total: bt, tax: g.tax, discounts: ds, surcharges: ss,
        )))
      }
      ((moneys: out-m, metas: out-mt, boxes: out-b), none)
    },
    draw: none,
    body: body,
  ))#loom-key]
}

/// Flattened `item` Leaf motif (ALL item math inlined, zero `motif()` wrapper!).
#let item(name, description: auto, quantity: auto, base-quantity: auto, unit: auto, date: auto, price: auto, total: auto, input-gross: auto, tax: auto, modifier: auto) = {
  let q-in = if quantity == auto { auto } else if type(quantity) == int { decimal(quantity) } else { _to-dec(quantity) }
  let bq-in = if base-quantity == auto { auto } else if type(base-quantity) == int { decimal(base-quantity) } else { _to-dec(base-quantity) }
  let p-in = if price == auto { auto } else if type(price) == int { decimal(price) } else { _to-dec(price) }
  let t-in = if total == auto { auto } else if type(total) == int { decimal(total) } else { _to-dec(total) }

  [#metadata((
    __v3: true, kind: "item", id: none, scope: _ITEM_SC, agg: _E_AGG_BOX, post: _E_POST_BOX,
    measure: (ctx, _) => {
      let loc = ctx.locale-box.value
      let tv = if ctx.at("tax-exempt-small-biz", default: false) {
        loc.small-biz-tax
      } else if tax != auto {
        if type(tax) == ratio { (loc.infer-tax)(tax) } else { tax }
      } else {
        let pt = ctx.at("tax", default: none)
        if pt == none { _TAX_0 } else if type(pt) == ratio { (loc.infer-tax)(pt) } else { pt }
      }

      let q = if q-in != auto { q-in } else { ctx.at("quantity", default: decimal("1")) }
      let bq = if bq-in != auto { bq-in } else { ctx.at("base-quantity", default: decimal("1")) }
      let q-mult = if bq == 1 { q } else { q / bq }
      let is-net = ctx.at("tax-mode", default: "exclusive") == "exclusive"
      let ig = if input-gross != auto { input-gross } else { ctx.at("input-gross", default: none) }
      let is-gross-in = if type(ig) == bool { ig } else { not is-net }
      let tr = tv.rate

      let tm = if is-net and is-gross-in { decimal("1") / (decimal("1") + tr) }
        else if (not is-net) and (not is-gross-in) { decimal("1") + tr }
        else { decimal("1") }

      let p = if p-in != auto { p-in * tm } else if t-in != auto { (t-in * tm) / q-mult } else { decimal("0") }
      let bp = calc.round(p, digits: 4)
      let bt = calc.round(bp * q-mult, digits: 2)
      let ft = bt
      let ds = (); let ss = ()
      if modifier != auto and type(modifier) == array and modifier.len() > 0 {
        for m in modifier {
          let is-rel = type(m.amount) == ratio
          let dv = if is-rel { _to-dec(float(m.amount)) } else { calc.round(_to-dec(m.amount), digits: 2) }
          let av = if is-rel { calc.round(dv * bt, digits: 2) } else { dv }
          let rec = (name: m.name, type: if is-rel { "relative" } else { "absolute" }, display: dv, absolute: av)
          ft += av
          if av < 0 { ds.push(rec) } else if av > 0 { ss.push(rec) }
        }
      }

      let u-key = if unit == auto { "piece" } else { unit }
      let u-disp = if type(u-key) == str { loc.units.at(u-key, default: u-key) } else { u-key }
      let desc = if description != auto { description } else { ctx.at("description", default: none) }
      let dt = if date != auto { date } else { ctx.at("date", default: none) }
      let tk = tv.category + ":" + str(tr)
      let ftax = (rate: tr, category: tv.category, grounds: tv.at("grounds", default: none))

      ((
        money: (total: ft, tk: tk, tax: ftax),
        meta: (has-date: dt != none, qty: q, uk: u-key, tk: tk),
        box: metadata((
          name: name, desc: desc, date: dt, qty: q, unit-disp: u-disp,
          price: bp, total: ft, unmod-total: bt, tax: ftax, discounts: ds, surcharges: ss,
        )),
      ), none)
    },
    draw: none,
    body: none,
  ))#loom-key]
}

#let modifier(name, description: none, amount: 0, input-gross: auto) = {
  let is-rel = type(amount) == ratio
  let amt = if is-rel { _to-dec(float(amount)) } else { _to-dec(amount) }
  [#metadata((
    __v3: true, kind: "modifier", id: none, scope: _MOD_SC, agg: _E_AGG_BOX, post: _E_POST_BOX,
    measure: (ctx, _) => ((
      name: name,
      type: if is-rel { "relative" } else { "absolute" },
      amount: if is-rel { amt } else { calc.round(amt, digits: 2) },
      is-gross: if input-gross != auto { input-gross } else { ctx.at("input-gross", default: false) },
    ), none),
    draw: none,
    body: none,
  ))#loom-key]
}
#let discount(name, description: none, amount: 0, input-gross: auto) = modifier(name, description: description, amount: -amount, input-gross: input-gross)
#let surcharge(name, description: none, amount: 0, input-gross: auto) = modifier(name, description: description, amount: amount, input-gross: input-gross)

#let payment-goal(days: none, date: none) = [#metadata((
  __v3: true, kind: "payment-goal", id: none, scope: _PG_SC, agg: _E_AGG_BOX, post: _PG_POST,
  measure: (_, _) => ((days: days, date: date), none),
  draw: (ctx, pub, _, _) => {
    let gross = ctx.at("li-total", default: (:)).at("gross", default: decimal("0"))
    let dl = if pub.date != none { "bis spätestens " + (if type(pub.date) == datetime { _fmt-date(pub.date) } else { pub.date }) }
      else if pub.days != none { "innerhalb von " + str(pub.days) + " Tagen" }
      else { "zeitnah" }
    [Bitte überweisen Sie den Gesamtbetrag von *#_fmt-eur(gross)* #dl ohne Abzug auf das unten genannte Konto.]
  },
  body: none,
))#loom-key]

#let signature(name: auto, signature: none) = [#metadata((
  __v3: true, kind: "signature", id: none, scope: _SIG_SC, agg: _E_AGG_BOX, post: _E_POST_BOX,
  measure: none,
  draw: (ctx, _, _, _) => {
    let nm = if name != auto { name } else { ctx.sender.name }
    block(breakable: false, {
      v(1em); ctx.locale-box.value.strings.closing; v(1em); signature
      if nm != none and nm != "" [#nm]
    })
  },
  body: none,
))#loom-key]

#let invoice(
  theme: none, locale: de-de-box, sender: (:), recipient: (:),
  tax-nr: none, date: datetime.today(), subject: auto, references: none,
  invoice-nr: none, tax: auto, tax-mode: "exclusive", tax-exempt-small-biz: false, zugferd: none, body,
) = {
  let loc-box = if type(locale) == content { locale } else { metadata(locale) }
  let loc = loc-box.value
  let th-box = if type(theme) == content { theme } else if type(theme) == function { metadata(theme()) } else { metadata(theme) }
  let s = sender
  if tax-nr != none { s.insert("tax-nr", tax-nr) }
  let ns = _norm-party(s, "sender")
  let nr = _norm-party(recipient, "recipient")
  let subj = if subject == auto { loc.strings.invoice } else { subject }
  let doc-subj = if invoice-nr != none { subj + " " + invoice-nr } else { subj }
  let doc-tax = if tax-exempt-small-biz { loc.small-biz-tax } else if tax != auto { tax } else { loc.default-vat }
  let refs = ()
  if ns.tax-nr != none and ns.tax-nr != "" { refs.push((loc.strings.tax-number, ns.tax-nr)) }
  if ns.vat-id != none and ns.vat-id != "" { refs.push((loc.strings.vat-id, ns.vat-id)) }
  if type(references) == array { refs = references } else if type(references) == dictionary { refs = references.pairs() }

  weave(
    inputs: (
      theme-box: th-box, locale-box: loc-box, sender: ns, recipient: nr,
      invoice-date: date, subject: doc-subj, references: refs, invoice-nr: invoice-nr,
      tax: doc-tax, tax-mode: tax-mode, tax-exempt-small-biz: tax-exempt-small-biz,
    ),
    root(body),
  )
}
