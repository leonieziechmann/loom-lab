// ==============================================================================
//  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
//  Tag     : [test] [neu]
//  Section : Anhang D.2, Anhang D.3
//  KI      : In Zusammenarbeit von Mensch und KI erstellt (Mischform).
// ==============================================================================
/*
 * Benchmark 06: Projektkalkulation (procedural IT offer generator)
 *
 * Entry points: `render-bench(loom, weave, inputs:, defaults:)` and
 * `make-bench(loom, ..knobs) -> (doc, injector, max-passes, expected)`.
 *
 * Knobs (sys.inputs): seed (42), num-elements (5000), motif-density (0.45),
 * max-depth (6), measure-ratio / draw-ratio (0.6/0.6), motif-complexity (0..2, def 1),
 * wrapper-chain-max (2), fixpoint-steps K (2; loop needs K+2 passes).
 * All money is int cents, rates are int basis points (exact fixpoint comparison).
 */

#import "../common.typ" as cm

/// Generator-specific knob defaults (merged over common.typ `knob-defaults`).
#let gen-defaults = (num-elements: 5000, max-depth: 6)


// ============================================================================
// Vocabulary (fictional customers and projects; all prices in cents)
// ============================================================================

#let customers = (
  "Stadtwerke Musterstadt GmbH",
  "Beispiel Logistik AG",
  "Musterklinikum Beispielstadt gGmbH",
  "Landkreis Musterland",
  "Muster & Partner Versicherungsgruppe",
  "Beispielhafen Verkehrsbetriebe GmbH",
)

#let projects = (
  "Einführung einer Kundenplattform",
  "Modernisierung des Abrechnungssystems",
  "Aufbau eines Datenportals",
  "Migration der Personalverwaltung in die Cloud",
  "Digitalisierung des Antragswesens",
  "Neuentwicklung der Einsatzplanung",
)

#let top-names = (
  "Projektmanagement und Steuerung", "Anforderungsanalyse", "Fachkonzeption", "Systemarchitektur",
  "Infrastruktur und Hosting", "Datenmigration", "Schnittstellen", "Backend-Entwicklung",
  "Frontend-Entwicklung", "Berechtigungen und Sicherheit", "Test und Qualitätssicherung",
  "Schulung und Dokumentation", "Rollout und Inbetriebnahme", "Betrieb und Hypercare",
  "Berichtswesen und Analytics", "Change-Management",
)

#let sub-names = (
  "Kick-off und Planung", "Ist-Analyse", "Soll-Konzept", "Feinkonzept", "Prototyp", "Umsetzung Stufe 1",
  "Umsetzung Stufe 2", "Review und Abnahme", "Workshops mit dem Fachbereich", "Datenbereinigung",
  "Probemigration", "Produktivmigration", "Lasttest", "Sicherheitsprüfung", "Pilotbetrieb", "Nacharbeiten",
  "Dokumentation", "Schulungskonzept", "Anwenderschulungen", "Key-User-Schulungen", "Monitoring",
  "Betriebshandbuch", "Schnittstelle Finanzbuchhaltung", "Schnittstelle Personalwesen",
  "Schnittstelle Dokumentenmanagement", "Berichtsvorlagen", "Datenmodell", "Rollenkonzept",
  "Fehlerbehebung", "Abnahmetest", "Go-live-Vorbereitung", "Hypercare-Phase", "Risikomanagement",
  "Stakeholder-Kommunikation", "Lizenzbeschaffung", "Barrierefreiheit",
)

#let labor-tasks = (
  "Workshop Anforderungsaufnahme", "Erstellung Fachkonzept", "Abstimmung mit dem Fachbereich",
  "Projektsteuerung und Berichtswesen", "Implementierung Geschäftslogik", "Implementierung REST-Schnittstelle",
  "Entwicklung Benutzeroberfläche", "Code-Review", "Erstellung Testfälle", "Testdurchführung",
  "Fehleranalyse und -behebung", "Datenanalyse und Mapping", "Entwicklung Migrationsskripte",
  "Konfiguration Zielsystem", "Einrichtung Build- und Deployment-Pipeline", "Erstellung Berechtigungskonzept",
  "Performance-Optimierung", "Erstellung Betriebsdokumentation", "Durchführung Schulung",
  "Vorbereitung Schulungsunterlagen", "Architekturberatung", "Sicherheitsanalyse", "Abnahmebegleitung",
  "Anwenderbetreuung vor Ort",
)

// (name, unit, qty-lo, qty-hi, price-lo, price-hi)
#let materials = (
  ("Lizenz Datenbankserver", "Stk.", 1, 4, 180000, 650000),
  ("Cloud-Rechenkapazität", "Monat", 3, 24, 12000, 95000),
  ("Backup-Speicher", "TB", 2, 40, 1500, 6000),
  ("Arbeitsplatzlizenz Fachanwendung", "Stk.", 10, 250, 2500, 18000),
  ("Reisekosten pauschal", "Reise", 1, 12, 18000, 65000),
  ("Schulungsraum inkl. Technik", "Tag", 1, 10, 28000, 75000),
  ("Testgeräte (Tablet)", "Stk.", 2, 15, 29000, 89000),
  ("Fremdleistung Penetrationstest", "pauschal", 1, 1, 450000, 1500000),
  ("Übersetzung Dokumentation", "Seite", 20, 300, 2500, 6500),
  ("SSL-Zertifikat", "Stk.", 1, 6, 4900, 29900),
  ("Monitoring-Lizenz", "Monat", 6, 36, 4500, 19000),
  ("Hardware-Token", "Stk.", 10, 120, 2900, 6900),
  ("Druck Schulungsunterlagen", "Satz", 10, 200, 800, 3500),
  ("Support- und Wartungsvertrag", "Monat", 6, 36, 25000, 120000),
  ("Externe Rechtsberatung Datenschutz", "Std.", 2, 20, 18000, 32000),
)

// (description, note, goes into the labor table)
#let incl-items = (
  ("Projektablage und Datenraum", "inkl.", false),
  ("Reisezeiten im Stadtgebiet", "inkl.", true),
  ("Abstimmungstermine vor Ort", "inkl.", true),
  ("Bereitstellung von Testdaten", "bauseits", false),
  ("Arbeitsplätze beim Auftraggeber", "bauseits", false),
  ("Zugänge und Berechtigungen", "bauseits", false),
  ("Protokollführung", "inkl.", true),
  ("Tägliche Datensicherung", "inkl.", false),
)

#let levels = ("lead", "senior", "dev", "junior")
#let level-labels = (lead: "Projektleitung", senior: "Senior", dev: "Entwicklung", junior: "Junior")
#let base-rates = (lead: 14500, senior: 12500, dev: 9800, junior: 7200)
#let base-rate-label = "Rahmenvertrag 2026"
#let base-team = "Kernteam Hamburg"

#let teams = (
  "Kernteam Hamburg", "Team Süd (München)", "Nearshore-Team Porto", "Partnerunternehmen Muster IT",
  "Team Berlin", "Kompetenzzentrum Daten",
)
#let rate-tables = (
  ("Nachunternehmervertrag", (lead: 13200, senior: 11000, dev: 8900, junior: 6500)),
  ("Einzelauftrag ohne Rahmenvertrag", (lead: 15900, senior: 13900, dev: 10900, junior: 7900)),
  ("Rahmenvertrag 2026", base-rates),
)
#let surcharges = (
  ("Rufbereitschaft", 2500), ("Eilzuschlag", 1500), ("Wochenend- und Feiertagsarbeit", 5000),
  ("Nearshore-Abschlag", -1500), ("Remote-Abschlag", -500),
)
#let discount-labels = ("Rahmenvertragsrabatt", "Mengenrabatt", "Treuerabatt", "Projektrabatt")

// Zuschlagskalkulation: (name, rate-lo bp, rate-hi bp); cycled with " (2)" etc.
#let chain-specs = (
  ("Materialgemeinkosten", 500, 1500),
  ("Fertigungsgemeinkosten", 800, 2000),
  ("Verwaltungsgemeinkosten", 500, 1200),
  ("Vertriebsgemeinkosten", 300, 900),
  ("Wagnis", 100, 500),
  ("Gewinnzuschlag", 500, 1500),
  ("Kundenskonto", 200, 300),
  ("Vertreterprovision", 200, 600),
  ("Sondereinzelkosten des Vertriebs", 50, 300),
  ("Finanzierungskosten", 100, 400),
)

#let vat-bp = 1900
#let col-ok = rgb("#2e6b34")
#let col-bad = rgb("#a02828")
#let col-muted = luma(95)


// ============================================================================
// Pure helpers shared by the generator (static values) and the motifs
// (runtime values). `c` is either the generator's scope mirror or the Loom
// `ctx`; both start without these keys, so defaults describe the root scope.
// ============================================================================

/// Applies a provider spec to a scope dictionary (generator mirror or ctx).
/// Surcharges and added discounts compose with the enclosing values.
#let apply-spec(c, p) = {
  let out = c
  out.insert("team", p.team)
  if p.kind == "rates" {
    out.insert("rates", p.rates)
    out.insert("rate-label", p.label)
  } else if p.kind == "surcharge" {
    let r = c.at("rates", default: base-rates)
    out.insert("rates", (
      lead: cm.add-bp(r.lead, p.bp),
      senior: cm.add-bp(r.senior, p.bp),
      dev: cm.add-bp(r.dev, p.bp),
      junior: cm.add-bp(r.junior, p.bp),
    ))
    out.insert("rate-label", c.at("rate-label", default: base-rate-label) + " " + (if p.bp < 0 { cm.minus } else { "+" }) + " " + p.label)
  } else if p.kind == "discount-set" {
    out.insert("discount", p.bp)
    out.insert("discount-label", p.label)
  } else if p.kind == "discount-add" {
    out.insert("discount", c.at("discount", default: 0) + p.bp)
    let prev = c.at("discount-label", default: none)
    out.insert("discount-label", if prev == none { p.label } else { prev + " + " + p.label })
  }
  out
}

/// Unit price of a position under scope `c` (hourly rate for labor).
#let unit-price(c, it, cx) = if it.level == none { it.price } else if cx >= 1 {
  c.at("rates", default: base-rates).at(it.level)
} else { base-rates.at(it.level) }

/// Net amount of a position under scope `c` (discount only from cx >= 1).
#let pos-amount(c, it, cx) = {
  let g = it.qty * unit-price(c, it, cx)
  if cx >= 1 { g - cm.apply-bp(g, c.at("discount", default: 0)) } else { g }
}

/// Text of the active conditions under scope `c`.
#let conditions-text(c, cx) = {
  let team = c.at("team", default: base-team)
  if cx == 0 { return [Leistungserbringung: #team.] }
  let r = c.at("rates", default: base-rates)
  let d = c.at("discount", default: 0)
  [Leistungserbringung: #team. Stundensätze »#c.at("rate-label", default: base-rate-label)«:
    Projektleitung #cm.fmt-money(r.lead), Senior #cm.fmt-money(r.senior), Entwicklung #cm.fmt-money(r.dev),
    Junior #cm.fmt-money(r.junior) je Std. #if d == 0 [Kein Rabatt.] else [Rabatt #cm.fmt-pct(d) (#c.at("discount-label", default: "Rabatt")).]]
}

#let callout(title, body, fill: luma(246), stroke: luma(200)) = block(
  width: 100%,
  fill: fill,
  stroke: (left: 1.5pt + stroke),
  inset: (x: 6pt, y: 4pt),
  radius: (right: 2pt),
  text(size: 8pt)[*#title* #body],
)

#let budget-status(amount, plan) = {
  let dev = cm.share-bp(amount - plan, plan)
  if dev <= 0 {
    text(fill: col-ok)[im Budget (#cm.fmt-pct(dev, plus: true) ggü. Plan)]
  } else {
    text(fill: col-bad)[Budget überschritten (#cm.fmt-pct(dev, plus: true) ggü. Plan)]
  }
}

#let stats-line(st) = [Statistik über #st.count direkt zugeordnete Positionen: min #cm.fmt-money(st.min) · Median #cm.fmt-money(st.median) · Mittel #cm.fmt-money(st.mean) · max #cm.fmt-money(st.max)]

/// Package header (used by the classic draw with Loom values and by the
/// static header with generator values; `direct` = none omits the share).
#let package-header(depth, id, name, sig, plan, direct, cx) = {
  let parts = (
    [Summe netto *#cm.fmt-money(sig.amount)*],
    if direct != none [#cm.fmt-pct(cm.share-bp(sig.amount, direct)) der Direktkosten],
    [#sig.n Positionen],
    [#cm.fmt-int(sig.hours) Std.],
    [Plan #cm.fmt-money(plan)],
    budget-status(sig.amount, plan),
  ).filter(x => x != none)
  heading(level: calc.min(depth + 2, 6))[AP #id #h(0.3em) #name]
  block(above: 0.35em, below: 0.7em, text(size: 8pt, fill: col-muted)[
    #parts.join[ · ]
    #if cx >= 1 {
      let vat = cm.apply-bp(sig.amount, vat-bp)
      [\ zzgl. USt #cm.fmt-pct(vat-bp): #cm.fmt-money(vat) · brutto #cm.fmt-money(sig.amount + vat)]
    }
    #if cx >= 2 and sig.at("stats", default: none) != none [\ #stats-line(sig.stats)]
  ])
}

#let package-frame(depth, body) = if depth == 0 { block(width: 100%, body) } else {
  block(width: 100%, inset: (left: 7pt), stroke: (left: 0.5pt + luma(175)), body)
}

#let table-title(title) = block(sticky: true, below: 0.4em, text(size: 8pt, weight: "bold", fill: col-muted, title))

#let position-table(cells) = table(
  columns: (auto, 1fr, auto, auto),
  align: (left, left, right, right),
  stroke: none,
  inset: (x: 4pt, y: 2.4pt),
  fill: (x, y) => if y > 0 and calc.even(y) { luma(246) },
  table.header([*Pos.-Nr.*], [*Beschreibung*], [*Menge × Einzelpreis*], [*Betrag*]),
  table.hline(stroke: 0.5pt),
  ..cells,
  table.hline(stroke: 0.5pt),
)


// ============================================================================
// Generator
// ============================================================================

/// Builds the benchmark document. Returns `(doc, injector, max-passes,
/// expected)`; `expected` is computed while generating, independent of Loom.
#let make-bench(
  loom,
  seed: 42,
  num-elements: 5000,
  motif-density: 0.45,
  max-depth: 6,
  measure-ratio: 0.6,
  draw-ratio: 0.6,
  motif-complexity: 1,
  wrapper-chain-max: 2,
  fixpoint-steps: 2,
) = {
  let v2 = loom.at("comemo-scope", default: false)
  let sc-dsl = if v2 { loom.scope } else { none }
  let managed = loom.motif.managed
  let plain = loom.motif.plain
  let compute = if v2 {
    (name: none, scope: (), measure: none, body) => managed(
      name,
      scope: scope,
      measure: (ctx, cd) => (measure(ctx, cd), none),
      body,
    )
  } else { loom.motif.compute }
  let content-motif = if v2 {
    (scope: (), draw: none, ..body) => plain(
      scope: scope,
      draw: (ctx, _, _, b) => draw(ctx, b),
      body.pos().first(default: none),
    )
  } else { loom.motif.content }
  let K = fixpoint-steps
  let cx = motif-complexity
  let wmax = wrapper-chain-max
  let pos-scope-labor-v2 = if v2 {
    (sc-dsl.build)({
      if cx >= 1 { (sc-dsl.get)("rates"); (sc-dsl.get)("discount") }
    })
  } else { none }
  let pos-scope-mat-v2 = if v2 {
    (sc-dsl.build)({
      if cx >= 1 { (sc-dsl.get)("discount") }
    })
  } else { none }
  let fig-scope-v2 = if v2 { (sc-dsl.build)((sc-dsl.get)("calc", "totals")) } else { none }
  let pkg-direct-scope-v2 = if v2 { (sc-dsl.build)((sc-dsl.get)("calc", "direct")) } else { none }
  let cond-scope-v2 = if v2 {
    (sc-dsl.build)({
      (sc-dsl.get)("team")
      if cx >= 1 {
        (sc-dsl.get)("rates")
        (sc-dsl.get)("rate-label")
        (sc-dsl.get)("discount")
        (sc-dsl.get)("discount-label")
      }
    })
  } else { none }
  let xref-scope-v2 = if v2 { (sc-dsl.build)((sc-dsl.get)("calc", "direct"), (sc-dsl.get)("calc", "index")) } else { none }
  let summary-scope-v2 = if v2 { (sc-dsl.build)((sc-dsl.get)("calc")) } else { none }
  let provider-scope-v2(p) = (sc-dsl.build)({
    (sc-dsl.put)("team", p.team)
    if p.kind == "rates" {
      (sc-dsl.put)("rates", p.rates)
      (sc-dsl.put)("rate-label", p.label)
    } else if p.kind == "surcharge" {
      (sc-dsl.put)("rates", (sc-dsl.compute)((sc-dsl.from)("rates", default: base-rates), r => (
        lead: cm.add-bp(r.lead, p.bp),
        senior: cm.add-bp(r.senior, p.bp),
        dev: cm.add-bp(r.dev, p.bp),
        junior: cm.add-bp(r.junior, p.bp),
      )))
      (sc-dsl.put)("rate-label", (sc-dsl.compute)((sc-dsl.from)("rate-label", default: base-rate-label), rl => rl + " " + (if p.bp < 0 { cm.minus } else { "+" }) + " " + p.label))
    } else if p.kind == "discount-set" {
      (sc-dsl.put)("discount", p.bp)
      (sc-dsl.put)("discount-label", p.label)
    } else if p.kind == "discount-add" {
      (sc-dsl.put)("discount", (sc-dsl.compute)((sc-dsl.from)("discount", default: 0), d => d + p.bp))
      (sc-dsl.put)("discount-label", (sc-dsl.compute)((sc-dsl.from)("discount-label", default: none), prev => if prev == none { p.label } else { prev + " + " + p.label }))
    }
  })

  let s = cm.rng(seed)
  // Independent stream for the chain (rates and keys; each figure draws its
  // wrappers from `cm.rng(key)`), so K does not change the document body.
  let (s, cs) = cm.rand-split(s)

  // --- Zuschlagskalkulation steps ------------------------------------------
  let steps = ()
  for i in range(1, K + 1) {
    let (name, lo, hi) = chain-specs.at(calc.rem(i - 1, chain-specs.len()))
    let cycle = calc.quo(i - 1, chain-specs.len())
    let (cs2, rate) = cm.rand-int(cs, lo, hi)
    let (cs3, key) = cm.rand-int(cs2, 0, 1073741823)
    cs = cs3
    steps.push((
      step: i,
      name: name + if cycle > 0 { " (" + str(cycle + 1) + ")" } else { "" },
      rate: rate,
      key: key,
    ))
  }
  let base-name(i) = if i == 1 { "Direktkosten" } else { "Zwischensumme nach " + steps.at(i - 2).name }

  // --- document frame --------------------------------------------------------
  let (s, customer) = cm.rand-pick(s, customers)
  let (s, project) = cm.rand-pick(s, projects)
  let (s, offer-no) = cm.rand-int(s, 100, 999)
  let n-top = calc.clamp(cm.div-round(num-elements, 400), 3, 12)
  let pool = top-names
  let tops = ()
  for j in range(n-top) {
    let (s2, idx) = cm.rand-int(s, 0, pool.len() - 1)
    s = s2
    tops.push((id: str(j + 1), name: pool.at(idx)))
    let _ = pool.remove(idx)
  }

  // --- provider spec: always consumes 4 numbers ------------------------------
  let provider-spec(s) = {
    let (s, team) = cm.rand-pick(s, teams)
    let (s, kind) = cm.rand-int(s, 0, 3)
    let (s, a) = cm.rand-int(s, 0, 11)
    let (s, b) = cm.rand-int(s, 0, 11)
    let p = if cx == 0 { (kind: "team", team: team) } else if kind == 0 {
      let (label, rates) = rate-tables.at(calc.rem(a, rate-tables.len()))
      (kind: "rates", team: team, label: label, rates: rates)
    } else if kind == 1 {
      let (label, bp) = surcharges.at(calc.rem(a, surcharges.len()))
      (kind: "surcharge", team: team, label: label, bp: bp)
    } else if kind == 2 {
      (kind: "discount-set", team: team, label: discount-labels.at(calc.rem(b, discount-labels.len())), bp: 200 + 50 * a)
    } else {
      (kind: "discount-add", team: team, label: "Zusatzrabatt Pilotprojekt", bp: 100 + 25 * b)
    }
    (s, p)
  }

  // --- one position row --------------------------------------------------------
  // Returns (s, row) with row = (labor, desc, qty, cell, counted, motif, amount, hours, kind).
  let gen-row(s, sc) = {
    let (s, roll) = cm.rand-int(s, 0, 99)
    if roll < 7 {
      let (s, inc) = cm.rand-pick(s, incl-items)
      let (desc, note, labor) = inc
      return (s, (
        labor: labor, desc: [#desc], qty: [pauschal], cell: emph(note),
        counted: false, motif: false, amount: 0, hours: 0, kind: "incl",
      ))
    }
    let labor = roll < 60
    let it = if labor {
      let (s2, task) = cm.rand-pick(s, labor-tasks)
      let (s3, level) = cm.rand-pick(s2, levels)
      let (s4, hrs) = cm.rand-int(s3, 2, 64)
      s = s4
      (desc: task + " – " + level-labels.at(level), unit: "Std.", qty: hrs, price: none, level: level)
    } else {
      let (s2, m) = cm.rand-pick(s, materials)
      let (name, unit, qlo, qhi, plo, phi) = m
      let (s3, q) = cm.rand-int(s2, qlo, qhi)
      let (s4, p) = cm.rand-int(s3, plo, phi)
      s = s4
      (desc: name, unit: unit, qty: q, price: cm.round-to(p, 50), level: none)
    }
    let hours = if labor { it.qty } else { 0 }
    let price = unit-price(sc, it, cx)
    let disc = if cx >= 1 { sc.at("discount", default: 0) } else { 0 }
    let amount = pos-amount(sc, it, cx)
    let qty-text = cm.fmt-int(it.qty) + cm.nbsp + it.unit + " × " + cm.fmt-money(price) + if disc != 0 {
      " " + cm.minus + " " + cm.fmt-pct(disc)
    } else { "" }
    let (s, reactive) = cm.rand-bool(s, motif-density)
    let (s, role) = cm.rand-role(s, measure-ratio, draw-ratio)
    if not reactive {
      return (s, (
        labor: labor, desc: [#it.desc], qty: [#qty-text], cell: [#cm.fmt-money(amount)],
        counted: true, motif: false, amount: amount, hours: hours, kind: "static",
      ))
    }
    let pos-scope-v2 = if v2 { if it.level != none { pos-scope-labor-v2 } else { pos-scope-mat-v2 } } else { none }
    let cell = if role == "classic" {
      managed(
        "position",
        ..(if v2 { (scope: pos-scope-v2) } else { (:) }),
        measure: (ctx, cd) => ((amount: pos-amount(ctx, it, cx), hours: hours), none),
        draw: (ctx, pub, view, body) => [#cm.fmt-money(pub.signal.amount)],
        none,
      )
    } else if role == "data" {
      compute(
        name: "position",
        ..(if v2 { (scope: pos-scope-v2) } else { (:) }),
        measure: (ctx, cd) => (amount: pos-amount(ctx, it, cx), hours: hours),
        [#cm.fmt-money(amount)],
      )
    } else {
      // render / neither: Bedarfsposition, shown from ctx but not counted
      content-motif(
        ..(if v2 { (scope: pos-scope-v2) } else { (:) }),
        draw: (ctx, body) => text(fill: col-muted)[(#cm.fmt-money(pos-amount(ctx, it, cx)))],
      )
    }
    let (s, cell) = cm.wrap-chain(s, cell, wmax, inline: true)
    let counted = role == "classic" or role == "data"
    (s, (
      labor: labor,
      desc: if counted [#it.desc] else [#emph[Bedarfsposition:] #it.desc],
      qty: [#qty-text],
      cell: cell,
      counted: counted,
      motif: true,
      amount: if counted { amount } else { 0 },
      hours: if counted { hours } else { 0 },
      kind: if counted { role } else { "render" },
    ))
  }

  // --- chain figure (always classic) ------------------------------------------
  let make-figure(st) = {
    let i = st.step
    let rate = st.rate
    managed(
      "figure",
      ..(if v2 { (scope: fig-scope-v2) } else { (:) }),
      measure: (ctx, cd) => {
        let base = ctx.at("calc", default: (:)).at("totals", default: ()).at(i - 1, default: 0)
        ((step: i, rate: rate, base: base, amount: cm.apply-bp(base, rate)), none)
      },
      draw: (ctx, pub, view, body) => {
        let f = pub.signal
        block(width: 100%, fill: luma(243), inset: (x: 6pt, y: 4pt), radius: 2pt, breakable: false, text(size: 8.5pt)[
          #text(size: 7.5pt, fill: col-muted)[Kalkulationsposten #i von #K (Zuschlagskalkulation, kalkuliert in diesem Arbeitspaket)] \
          *#st.name* (#cm.fmt-pct(f.rate) auf #base-name(i) #cm.fmt-money(f.base)): *#cm.fmt-money(f.amount)*
          #h(1fr) Zwischensumme #cm.fmt-money(f.base + f.amount)
        ])
      },
      none,
    )
  }

  // --- work package (recursive) ---------------------------------------------------
  // kind: "top" | "classic" | "data" | "render" | "neither" | "static"
  // Returns (s, node, info). info.c-* are the static counted amounts the
  // nearest measuring ancestor has to add as constants; info.r-amts the
  // position amounts of this node's measuring region (for statistics).
  let gen-package(s, depth, quota, sc, id, name, kind, figs, top-idx) = {
    let measured = kind == "top" or kind == "classic" or kind == "data"
    let (s, prov-roll) = cm.rand-bool(s, 0.2)
    let (s, pv) = provider-spec(s)
    let is-prov = kind == "neither" or prov-roll
    let isc = if is-prov { apply-spec(sc, pv) } else { sc }

    // structure
    let (s, n-sub) = cm.rand-int(s, 1, 3)
    let (s, own-pct) = cm.rand-int(s, 20, 40)
    let remaining = max-depth - depth - 1 // package levels still allowed below
    if remaining <= 0 or quota < 8 { n-sub = 0 }
    // Small budget per remaining level: grow a narrow (deep) subtree.
    if quota < 12 * (remaining + 1) { n-sub = calc.min(n-sub, 1) }
    let own = if n-sub == 0 { quota } else { calc.max(3, cm.div-round(quota * own-pct, 100)) }
    n-sub = calc.min(n-sub, calc.quo(quota - own, 4))
    if n-sub == 0 { own = quota }

    let parts = ()
    let elements = 0
    let motifs = 0

    // description paragraph (static)
    let (s, n-sent) = cm.rand-int(s, 2, 4)
    let (s, para) = cm.filler-paragraph(s, sentences: n-sent)
    let (s, w) = cm.wrap-chain(s, par(para), wmax)
    parts.push(w)
    elements += 1
    let budget = own - 1

    // scope list (static)
    if budget >= 9 {
      let (s2, m) = cm.rand-int(s, 2, 4)
      s = s2
      let items = ()
      for _ in range(m) {
        let (s3, t) = cm.filler-sentence(s)
        s = s3
        items.push(t)
      }
      let (s4, w) = cm.wrap-chain(s, block[#text(size: 8.5pt, weight: "bold")[Leistungsumfang] #list(..items)], wmax)
      s = s4
      parts.push(w)
      elements += m
      budget -= m
    }

    // conditions callout (providers always show their conditions)
    if is-prov {
      let (s2, reactive) = cm.rand-bool(s, motif-density)
      s = s2
      let c = if reactive {
        motifs += 1
        content-motif(
          ..(if v2 { (scope: cond-scope-v2) } else { (:) }),
          draw: (ctx, body) => callout([Konditionen in diesem Arbeitspaket:], conditions-text(ctx, cx)),
        )
      } else { callout([Konditionen in diesem Arbeitspaket:], conditions-text(isc, cx)) }
      let (s3, w) = cm.wrap-chain(s, c, wmax)
      s = s3
      parts.push(w)
      elements += 1
      budget -= 1
    }

    // cross-reference to another top-level package (global state)
    if budget >= 6 {
      let (s2, want) = cm.rand-bool(s, 0.5)
      let (s3, t) = cm.rand-int(s2, 0, n-top - 2)
      let (s4, reactive) = cm.rand-bool(s3, motif-density)
      s = s4
      if want {
        let target = tops.at(if t >= top-idx { t + 1 } else { t })
        let c = if reactive {
          motifs += 1
          content-motif(
            ..(if v2 { (scope: xref-scope-v2) } else { (:) }),
            draw: (ctx, body) => {
              let calc-state = ctx.at("calc", default: (:))
              let e = calc-state.at("index", default: (:)).at(target.id, default: (amount: 0))
              callout([Querverweis:], [Die Leistungen bauen auf AP #target.id »#target.name« auf (dort kalkuliert mit #cm.fmt-money(e.amount), #cm.fmt-pct(cm.share-bp(e.amount, calc-state.at("direct", default: 0))) der Direktkosten).])
            },
          )
        } else {
          callout([Querverweis:], [Die Leistungen bauen auf AP #target.id »#target.name« auf.])
        }
        let (s5, w) = cm.wrap-chain(s, c, wmax)
        s = s5
        parts.push(w)
        elements += 1
        budget -= 1
      }
    }

    // position rows
    let rows = calc.max(1, budget)
    let labor-rows = ()
    let mat-rows = ()
    let amount = 0
    let n = 0
    let hours = 0
    let c-amount = 0
    let c-n = 0
    let c-hours = 0
    let c-amts = ()
    let r-amts = ()
    for _ in range(rows) {
      let (s2, row) = gen-row(s, isc)
      s = s2
      if row.labor { labor-rows.push(row) } else { mat-rows.push(row) }
      if row.motif { motifs += 1 }
      if row.counted {
        amount += row.amount
        n += 1
        hours += row.hours
        if cx >= 2 { r-amts.push(row.amount) }
        if not row.motif {
          c-amount += row.amount
          c-n += 1
          c-hours += row.hours
          if cx >= 2 { c-amts.push(row.amount) }
        }
      }
    }
    elements += rows
    let no = 0
    for (title, rs) in (("Personalleistungen", labor-rows), ("Sach- und Fremdleistungen", mat-rows)) {
      if rs.len() == 0 { continue }
      let cells = ()
      for row in rs {
        no += 1
        cells.push([#(id + "." + (if no < 10 { "0" } else { "" }) + str(no))])
        cells.push(row.desc)
        cells.push(row.qty)
        cells.push(row.cell)
      }
      let (s2, w) = cm.wrap-chain(s, position-table(cells), wmax)
      s = s2
      parts.push(table-title(title))
      parts.push(w)
    }

    // sub-packages (quotas) and figure distribution
    let quotas = ()
    if n-sub > 0 {
      let weights = ()
      for _ in range(n-sub) {
        let (s2, wt) = cm.rand-int(s, 1, 3)
        s = s2
        weights.push(wt)
      }
      let rest = quota - own
      let wsum = weights.sum()
      let acc = 0
      for (j, wt) in weights.enumerate() {
        let q = if j == n-sub - 1 { rest - acc } else { calc.max(1, calc.quo(rest * wt, wsum)) }
        acc += q
        quotas.push(calc.max(1, q))
      }
    }
    let here = ()
    let sub-figs = range(n-sub).map(_ => ())
    for f in figs {
      let d = if n-sub == 0 { 0 } else { calc.rem(calc.quo(f.key, calc.pow(5, depth)), n-sub + 1) }
      if d == 0 { here.push(f) } else { sub-figs.at(d - 1).push(f) }
    }
    for f in here {
      // wrappers from the figure's own key (chain stream), so the main
      // stream `s` and with it the rest of the document do not depend on K
      let (_, w) = cm.wrap-chain(cm.rng(f.key), make-figure(f), wmax)
      parts.push(w)
      elements += 1
      motifs += 1
    }

    let packages = 1
    let providers = if is-prov { 1 } else { 0 }
    let levels-reached = 1
    for j in range(n-sub) {
      let (s2, reactive) = cm.rand-bool(s, motif-density)
      let (s3, role) = cm.rand-role(s2, measure-ratio, draw-ratio)
      let (s4, sub-name) = cm.rand-pick(s3, sub-names)
      let sub-kind = if reactive { role } else { "static" }
      let (s5, node, info) = gen-package(
        s4, depth + 1, quotas.at(j), isc, id + "." + str(j + 1), sub-name, sub-kind, sub-figs.at(j), top-idx,
      )
      s = s5
      parts.push(node)
      amount += info.amount
      n += info.n
      hours += info.hours
      elements += info.elements
      motifs += info.motifs
      packages += info.packages
      providers += info.providers
      levels-reached = calc.max(levels-reached, info.levels + 1)
      if not info.measured {
        c-amount += info.c-amount
        c-n += info.c-n
        c-hours += info.c-hours
        c-amts += info.c-amts
        r-amts += info.r-amts
      }
    }

    // budget plan of this package
    let (s, plan-pct) = cm.rand-int(s, 85, 118)
    let plan = calc.max(50000, cm.round-to(cm.mul-div(amount, plan-pct, 100), 10000))
    let totals = (amount: amount, n: n, hours: hours)
    let st = if cx >= 2 and measured { cm.stats(r-amts) } else { none }
    let static-sig = if st == none { totals } else { totals + (stats: st) }
    let inner = parts.join(parbreak())
    let static-header = package-header(depth, id, name, static-sig, plan, none, cx)

    let node = if measured {
      motifs += 1
      let measure = (ctx, cd) => {
        let a = c-amount
        let k = c-n
        let hh = c-hours
        let amts = c-amts
        let figures = (:)
        for x in cd {
          if type(x) != dictionary or x.at("type", default: none) != "frame" { continue }
          let v = x.signal
          if x.kind == "position" {
            a += v.amount
            k += 1
            hh += v.hours
            if cx >= 2 { amts.push(v.amount) }
          } else if x.kind == "package" {
            a += v.amount
            k += v.n
            hh += v.hours
            for (fk, fv) in v.figures { figures.insert(fk, fv) }
          } else if x.kind == "figure" {
            figures.insert(str(v.step), (rate: v.rate, base: v.base, amount: v.amount))
          }
        }
        let sig = (id: id, name: name, amount: a, n: k, hours: hh, figures: figures)
        if cx >= 2 { sig.insert("stats", cm.stats(amts)) }
        (sig, none)
      }
      if kind == "data" {
        managed("package", measure: measure, package-frame(depth, static-header + inner))
      } else {
        managed(
          "package",
          ..(if v2 { (scope: pkg-direct-scope-v2) } else { (:) }),
          measure: measure,
          draw: (ctx, pub, view, body) => package-frame(depth, package-header(
            depth, id, name, pub.signal, plan, ctx.at("calc", default: (:)).at("direct", default: 0), cx,
          ) + body),
          inner,
        )
      }
    } else if kind == "render" {
      motifs += 1
      let kpi = content-motif(
        ..(if v2 { (scope: pkg-direct-scope-v2) } else { (:) }),
        draw: (ctx, body) => block(below: 0.7em, text(size: 8pt, fill: col-muted)[
          Kennzahl aus der Gesamtkalkulation: Anteil dieses Teilpakets an den Direktkosten
          #cm.fmt-pct(cm.share-bp(amount, ctx.at("calc", default: (:)).at("direct", default: 0))).
        ]),
      )
      package-frame(depth, static-header + kpi + inner)
    } else {
      package-frame(depth, static-header + inner)
    }
    if is-prov {
      motifs += 1
      node = if v2 {
        plain(scope: provider-scope-v2(pv), node)
      } else {
        plain(scope: ctx => apply-spec(ctx, pv), measure: cm.pass-through, node)
      }
    }

    (s, node, (
      measured: measured,
      amount: amount,
      n: n,
      hours: hours,
      stats: st,
      c-amount: if measured { 0 } else { c-amount },
      c-n: if measured { 0 } else { c-n },
      c-hours: if measured { 0 } else { c-hours },
      c-amts: if measured { () } else { c-amts },
      r-amts: if measured { () } else { r-amts },
      elements: elements,
      motifs: motifs,
      packages: packages,
      providers: providers,
      levels: levels-reached,
    ))
  }

  // --- top-level packages -----------------------------------------------------------
  // Top-level quotas with random weights, so the packages differ in size.
  let front-elements = 3
  let total-quota = calc.max(n-top, num-elements - front-elements)
  let top-weights = ()
  for _ in range(n-top) {
    let (s2, wt) = cm.rand-int(s, 2, 7)
    s = s2
    top-weights.push(wt)
  }
  let top-wsum = top-weights.sum()
  let top-nodes = ()
  let pk-expected = ()
  let direct = 0
  let positions = 0
  let hours = 0
  let elements = front-elements
  let motifs = 1
  let packages = 0
  let providers = 0
  let levels-reached = 0
  for (j, t) in tops.enumerate() {
    let figs = steps.filter(st => calc.rem(st.step - 1, n-top) == j)
    let quota = calc.max(1, calc.quo(total-quota * top-weights.at(j), top-wsum))
    let (s2, node, info) = gen-package(s, 0, quota, (:), t.id, t.name, "top", figs, j)
    s = s2
    top-nodes.push(node)
    let e = (id: t.id, name: t.name, amount: info.amount, n: info.n, hours: info.hours)
    if info.stats != none { e.insert("stats", info.stats) }
    pk-expected.push(e)
    direct += info.amount
    positions += info.n
    hours += info.hours
    elements += info.elements
    motifs += info.motifs
    packages += info.packages
    providers += info.providers
    levels-reached = calc.max(levels-reached, info.levels)
  }

  // --- expected (independent of Loom) ---------------------------------------------
  let chain = (direct,)
  let running = direct
  for st in steps {
    let a = cm.apply-bp(running, st.rate)
    chain.push((rate: st.rate, base: running, amount: a))
    running += a
  }
  let vat = cm.apply-bp(running, vat-bp)
  let expected = (
    chain: chain,
    positions: positions,
    hours: hours,
    net: running,
    vat: vat,
    gross: running + vat,
    packages: pk-expected,
    top3: cm.top-n(pk-expected, 3, key: p => p.amount).map(p => (
      id: p.id,
      amount: p.amount,
      share: cm.share-bp(p.amount, direct),
    )),
    elements: elements,
    meta: (
      top-packages: n-top,
      packages: packages,
      levels: levels-reached,
      providers: providers,
      motifs: motifs,
      figures: K,
    ),
  )

  // --- injector: global state from the root payload only ------------------------------
  let empty-figure = (rate: 0, base: 0, amount: 0)
  let injector = (ctx, payload) => {
    let direct = 0
    let positions = 0
    let hours = 0
    let figures = (:)
    let packages = ()
    let index = (:)
    for x in payload {
      if type(x) != dictionary or x.at("type", default: none) != "frame" or x.kind != "package" { continue }
      let p = x.signal
      direct += p.amount
      positions += p.n
      hours += p.hours
      for (k, v) in p.figures { figures.insert(k, v) }
      let e = (id: p.id, name: p.name, amount: p.amount, n: p.n, hours: p.hours)
      if "stats" in p { e.insert("stats", p.stats) }
      packages.push(e)
      index.insert(p.id, e)
    }
    let chain = (direct,)
    let totals = (direct,)
    for i in range(1, K + 1) {
      let f = figures.at(str(i), default: empty-figure)
      chain.push(f)
      totals.push(f.base + f.amount)
    }
    (calc: (direct: direct, positions: positions, hours: hours, chain: chain, totals: totals, packages: packages, index: index))
  }

  // --- Kalkulationsübersicht (render-only, reads the global state) ----------------------
  let summary = content-motif(
    ..(if v2 { (scope: summary-scope-v2) } else { (:) }),
    draw: (ctx, body) => {
    let c = ctx.at("calc", default: (:))
    let direct = c.at("direct", default: 0)
    let chain = c.at("chain", default: (direct,) + ((empty-figure,) * K))
    let net = if K == 0 { chain.at(0) } else { chain.last().base + chain.last().amount }
    let vat = cm.apply-bp(net, vat-bp)
    let pks = c.at("packages", default: ())
    let top3 = cm.top-n(pks, 3, key: p => p.amount).map(p => (id: p.id, amount: p.amount, share: cm.share-bp(p.amount, direct)))
    let actual = (
      chain: chain,
      positions: c.at("positions", default: 0),
      hours: c.at("hours", default: 0),
      net: net,
      vat: vat,
      gross: net + vat,
      packages: pks,
      top3: top3,
    )

    let scheme = (
      [Direktkosten], [Summe aller #cm.fmt-int(actual.positions) kalkulierten Positionen (#cm.fmt-int(actual.hours) Std.)],
      [*#cm.fmt-money(direct)*],
    )
    for (i, f) in chain.enumerate().slice(1) {
      let st = steps.at(i - 1)
      scheme += (
        [#("+ " + st.name)], [#cm.fmt-pct(f.rate) auf #cm.fmt-money(f.base)], [#cm.fmt-money(f.amount)],
      )
    }
    scheme += (
      table.hline(stroke: 0.5pt),
      [*Angebotspreis netto*], [], [*#cm.fmt-money(net)*],
      [zzgl. Umsatzsteuer], [#cm.fmt-pct(vat-bp) auf #cm.fmt-money(net)], [#cm.fmt-money(vat)],
      table.hline(stroke: 0.5pt),
      [*Angebotspreis brutto*], [], [*#cm.fmt-money(net + vat)*],
    )
    let pk-cells = ()
    for p in pks {
      pk-cells += (
        [#p.id], [#p.name], [#p.n], [#cm.fmt-int(p.hours)], [#cm.fmt-money(p.amount)],
        [#cm.fmt-pct(cm.share-bp(p.amount, direct))],
      )
      if cx >= 2 { pk-cells += ([#cm.fmt-money(p.stats.median)], [#cm.fmt-money(p.stats.max)]) }
    }
    let pk-head = ([*AP*], [*Bezeichnung*], [*Pos.*], [*Std.*], [*Betrag netto*], [*Anteil*])
    if cx >= 2 { pk-head += ([*Median Pos.*], [*max. Pos.*]) }
    block(width: 100%, stroke: 0.6pt + luma(120), inset: 8pt, radius: 2pt)[
      #text(size: 8pt, fill: col-muted)[Alle Beträge werden aus den Positionen des Leistungsverzeichnisses berechnet (Stand der Kalkulation).]
      #table(
        columns: (auto, 1fr, auto),
        align: (left, left, right),
        stroke: none,
        inset: (x: 4pt, y: 2.6pt),
        ..scheme,
      )
      #v(4pt)
      #text(weight: "bold")[Arbeitspakete]
      #table(
        columns: if cx >= 2 { (auto, 1fr, auto, auto, auto, auto, auto, auto) } else { (auto, 1fr, auto, auto, auto, auto) },
        align: (x, y) => if x == 1 { left } else if x == 0 { left } else { right },
        stroke: none,
        inset: (x: 4pt, y: 2.2pt),
        fill: (x, y) => if y > 0 and calc.even(y) { luma(245) },
        table.header(..pk-head),
        table.hline(stroke: 0.5pt),
        ..pk-cells,
      )
      #v(2pt)
      Die drei größten Arbeitspakete:
      #top3.enumerate().map(((i, t)) => [#(i + 1). AP #t.id »#c.at("index", default: (:)).at(t.id, default: (name: "?")).name« mit #cm.fmt-money(t.amount) (#cm.fmt-pct(t.share))]).join[; ].
    ]
    cm.emit-actual(actual)
  })

  // --- document ---------------------------------------------------------------------
  let (s, intro) = cm.filler-paragraph(s, sentences: 4)
  let (s, closing) = cm.filler-paragraph(s, sentences: 3)
  let meta-row(k, v) = ([#k], [#v])
  let doc = (
    align(center, block(below: 1.2em)[
      #text(size: 18pt, weight: "bold")[Projektkalkulation] \
      #text(size: 11pt)[#project] \
      #text(size: 9pt, fill: col-muted)[Angebot Nr. 2026-#offer-no für #customer]
    ]),
    table(
      columns: (auto, 1fr),
      stroke: none,
      inset: (x: 4pt, y: 2pt),
      ..meta-row([*Auftraggeber*], customer),
      ..meta-row([*Projekt*], project),
      ..meta-row([*Angebotsnummer*], [2026-#offer-no]),
      ..meta-row([*Kalkulationsbasis*], [Stundensätze #base-rate-label, Beträge netto in Euro, Umsatzsteuer #cm.fmt-pct(vat-bp)]),
      ..meta-row([*Gliederung*], [#n-top Arbeitspakete, Zuschlagskalkulation in #K Stufen]),
    ),
    par(intro),
    heading(level: 1)[Kalkulationsübersicht],
    summary,
    heading(level: 1)[Leistungsverzeichnis],
    par[Die folgenden Arbeitspakete enthalten alle kalkulierten Positionen. Bedarfspositionen sind gekennzeichnet; ihre Beträge stehen in Klammern und sind nicht in den Summen enthalten.],
    ..top-nodes,
    heading(level: 1)[Annahmen und Bedingungen],
    par(closing),
  ).join()

  (
    doc: doc,
    injector: injector,
    max-passes: cm.bench-max-passes(K),
    expected: expected,
  )
}

/// Entry point used by main.typ and the verify runners.
#let render-bench(loom, weave, inputs: sys.inputs, defaults: (:)) = {
  let k = cm.read-knobs(inputs, defaults: gen-defaults + defaults)
  let b = make-bench(loom, ..k)
  show: cm.bench-page
  set heading(numbering: none)
  show heading: set block(above: 1.0em, below: 0.45em)
  show heading: set text(size: 9.5pt)
  show heading.where(level: 1): set text(size: 13pt)
  show heading.where(level: 2): set text(size: 11pt)
  show heading.where(level: 3): set text(size: 10pt)
  cm.emit-bench(weave, b, force-max-passes: cm.forced-max-passes(inputs))
}
