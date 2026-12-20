// ==============================================================================
//  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
//  Tag     : [test] [neu]
//  Section : Anhang D.2, Anhang D.3
//  KI      : In Zusammenarbeit von Mensch und KI erstellt (Mischform).
// ==============================================================================
/*
 * Shared helpers for procedural generators (06, 07, 11):
 *   1. Deterministic 31-bit LCG PRNG (`(state, value)`)
 *   2. Commercial integer arithmetic (cents, basis points) & German formatting
 *   3. Loom frame/aggregation helpers, German filler prose, knob parsing & bench emission
 */


// ============================================================================
// 1. Deterministic PRNG
// ============================================================================
//
// 31-bit linear congruential generator (glibc constants):
//   s' = (1103515245 * s + 12345) mod 2^31      (full period 2^31)
// Draws map the new state to the requested range with its high bits
// (multiply-shift), which avoids the short periods of the low LCG bits.
// Seeds and split streams go through an avalanche mixer first, so
// consecutive seeds (42, 43, ...) give unrelated streams.
// All products stay below 2^63 and fit Typst's 64-bit integers.
// Cost: every Typst operation is interpreted (~0.3-0.5 us each, a closure
// call ~2 us), so the hot functions below inline the LCG step instead of
// calling a helper; one draw costs about 7 us.

#let _lcg-mask = 2147483647 // 2^31 - 1
#let _lcg-mod = 2147483648 // 2^31

// Avalanche mixer for seeding / splitting (bijection on 31 bits).
#let _mix(h) = {
  let x = (h.bit-xor(h.bit-rshift(15)) * 739982445).bit-and(_lcg-mask)
  x = (x.bit-xor(x.bit-rshift(12)) * 695872825).bit-and(_lcg-mask)
  x.bit-xor(x.bit-rshift(15))
}

/// Creates a PRNG state from an integer seed (or a numeric string).
/// Any integer is accepted; it is reduced modulo 2^31 and mixed.
///
/// -> int
#let rng(
  /// -> int | str
  seed,
) = _mix(calc.rem-euclid(int(seed), _lcg-mod))

/// Uniform integer in the inclusive range `[lo, hi]`.
/// Requires `hi - lo + 1 <= 2^32`. If `hi <= lo`, returns `lo` (the state
/// still advances, so the consumption pattern does not depend on the range).
///
/// -> (int, int)
#let rand-int(state, lo, hi) = {
  let s = (1103515245 * state + 12345).bit-and(2147483647)
  if hi <= lo { return (s, lo) }
  (s, lo + (s * (hi - lo + 1)).bit-rshift(31))
}

/// `true` with probability `p` (`p <= 0` never, `p >= 1` always).
///
/// -> (int, bool)
#let rand-bool(state, p) = {
  let s = (1103515245 * state + 12345).bit-and(2147483647)
  (s, s < p * 2147483648)
}

/// Uniformly picks one item of a non-empty array.
///
/// -> (int, any)
#let rand-pick(state, items) = {
  let s = (1103515245 * state + 12345).bit-and(2147483647)
  (s, items.at((s * items.len()).bit-rshift(31)))
}

/// Picks one item with the given non-negative weights (ints or floats,
/// same length as `items`, positive sum).
///
/// -> (int, any)
#let rand-weighted(state, items, weights) = {
  let s = (1103515245 * state + 12345).bit-and(2147483647)
  let r = s / 2147483648 * weights.sum()
  for (i, w) in weights.enumerate() {
    if r < w { return (s, items.at(i)) }
    r -= w
  }
  (s, items.last())
}

/// Derives an independent child stream, e.g. to generate a subtree whose
/// content must not depend on how many numbers its siblings consumed.
/// Consumes one number. Returns `(state, child-state)`.
///
/// -> (int, int)
#let rand-split(state) = {
  let s = (1103515245 * state + 12345).bit-and(2147483647)
  (s, _mix(s.bit-xor(1431655765)))
}

/// Role of a reactive element, decided by two independent draws
/// (`has-measure` with `measure-ratio`, then `has-draw` with `draw-ratio`):
/// - "classic": measure + draw
/// - "data":    measure only
/// - "render":  draw only
/// - "neither": no measure, no draw (leaves become "render", branches
///              become scope providers with a pass-through measure)
/// Always consumes exactly two numbers.
///
/// -> (int, str)
#let rand-role(state, measure-ratio, draw-ratio) = {
  let s1 = (1103515245 * state + 12345).bit-and(2147483647)
  let s2 = (1103515245 * s1 + 12345).bit-and(2147483647)
  let m = s1 < measure-ratio * 2147483648
  let d = s2 < draw-ratio * 2147483648
  (s2, if m and d { "classic" } else if m { "data" } else if d { "render" } else { "neither" })
}


// ============================================================================
// 2. Integer arithmetic with commercial rounding
// ============================================================================

/// Integer division `a / b` rounded half away from zero
/// ("kaufmännisches Runden"). `b` must not be 0.
///
/// -> int
#let div-round(a, b) = {
  if b < 0 {
    a = -a
    b = -b
  }
  if a >= 0 { calc.quo(2 * a + b, 2 * b) } else { -calc.quo(b - 2 * a, 2 * b) }
}

/// `v * num / den`, rounded commercially (e.g. scaling a quantity by
/// target servings / base servings). `den` must not be 0.
///
/// -> int
#let mul-div(v, num, den) = div-round(v * num, den)

/// Applies a rate in basis points: `amount * bp / 10000`, rounded
/// (e.g. `apply-bp(net, 1900)` is 19 % VAT).
///
/// -> int
#let apply-bp(amount, bp) = {
  let x = amount * bp
  if x >= 0 { calc.quo(x + 5000, 10000) } else { -calc.quo(5000 - x, 10000) }
}

/// Amount plus a surcharge in basis points (`amount + apply-bp(amount, bp)`).
///
/// -> int
#let add-bp(amount, bp) = {
  let x = amount * bp
  amount + if x >= 0 { calc.quo(x + 5000, 10000) } else { -calc.quo(5000 - x, 10000) }
}

/// Share of `part` in `whole` in basis points, rounded; 0 if `whole == 0`.
/// Safe to call with an empty or partial global state.
///
/// -> int
#let share-bp(part, whole) = if whole == 0 { 0 } else { div-round(part * 10000, whole) }

/// Splits a gross amount into net and tax for a tax rate in basis points.
/// `net + tax == gross` always holds.
///
/// -> (net: int, tax: int)
#let split-gross(gross, bp) = {
  let net = div-round(gross * 10000, 10000 + bp)
  (net: net, tax: gross - net)
}

/// Rounds `v` commercially to a multiple of `step` (e.g. 5 cents, 100 cents).
///
/// -> int
#let round-to(v, step) = div-round(v, step) * step


// ============================================================================
// 3. German number formatting
// ============================================================================

#let nbsp = "\u{00A0}"
#let minus = "\u{2212}"
#let _pow10 = (1, 10, 100, 1000, 10000, 100000, 1000000, 10000000, 100000000, 1000000000)

// Thousands grouping of a non-negative int >= 1000 ("1.234.567").
// Callers handle `ip < 1000` inline (the common case, no closure call).
#let _group(ip) = {
  if ip < 1000000 { return str(calc.quo(ip, 1000)) + "." + str(1000 + calc.rem(ip, 1000)).slice(1) }
  let parts = ()
  let x = ip
  while x >= 1000 {
    parts.push(str(1000 + calc.rem(x, 1000)).slice(1))
    x = calc.quo(x, 1000)
  }
  parts.push(str(x))
  parts.rev().join(".")
}

/// Integer with German thousands separators: `12345 -> "12.345"`,
/// `-5 -> "−5"`. Floats are rounded half away from zero first.
/// With `plus: true`, positive values get a leading "+".
///
/// -> str
#let fmt-int(n, plus: false) = {
  let v = if type(n) == float { int(calc.round(n)) } else { n }
  let a = if v < 0 { -v } else { v }
  let g = if a < 1000 { str(a) } else { _group(a) }
  if v < 0 { minus + g } else if plus and v > 0 { "+" + g } else { g }
}

/// Fixed-point integer with `digits` implied decimal places (0..9):
/// `fmt-fixed(123456, 2) -> "1.234,56"`, `fmt-fixed(-5, 2) -> "−0,05"`.
///
/// -> str
#let fmt-fixed(v, digits, plus: false) = {
  if digits <= 0 { return fmt-int(v, plus: plus) }
  let p = _pow10.at(digits)
  let a = if v < 0 { -v } else { v }
  let ip = calc.quo(a, p)
  let sign = if v < 0 { minus } else if plus and v > 0 { "+" } else { "" }
  sign + (if ip < 1000 { str(ip) } else { _group(ip) }) + "," + str(p + calc.rem(a, p)).slice(1)
}

/// Real number (int or float) rounded half away from zero to `digits`
/// decimals: `fmt-num(1234.567) -> "1.234,57"`, `fmt-num(2.5, digits: 0) -> "3"`.
///
/// -> str
#let fmt-num(x, digits: 2, plus: false) = {
  let d = calc.max(digits, 0)
  let v = if type(x) == int { x * _pow10.at(d) } else { int(calc.round(x * _pow10.at(d))) }
  fmt-fixed(v, d, plus: plus)
}

/// Money in cents: `123456 -> "1.234,56 €"`, `0 -> "0,00 €"`,
/// `-99 -> "−0,99 €"`.
///
/// -> str
#let fmt-money(cents, plus: false) = {
  // Inlined fmt-fixed(cents, 2): the hottest formatter (~12 us per call).
  let a = if cents < 0 { -cents } else { cents }
  let ip = calc.quo(a, 100)
  let sign = if cents < 0 { minus } else if plus and cents > 0 { "+" } else { "" }
  sign + (if ip < 1000 { str(ip) } else { _group(ip) }) + "," + str(100 + calc.rem(a, 100)).slice(1) + "\u{00A0}€"
}

/// Percentage from basis points: `1234 -> "12,34 %"`, `1900 -> "19,00 %"`.
///
/// -> str
#let fmt-pct(bp, plus: false) = fmt-fixed(bp, 2, plus: plus) + nbsp + "%"

/// Quantity with unit, `value` as fixed-point with `digits` decimals:
/// `fmt-qty(1500, "g") -> "1.500 g"`, `fmt-qty(1250, "kg", digits: 3) -> "1,250 kg"`.
/// `unit: none` or `""` omits the unit.
///
/// -> str
#let fmt-qty(value, unit, digits: 0) = {
  let s = fmt-fixed(value, digits)
  if unit == none or unit == "" { s } else { s + nbsp + unit }
}


// ============================================================================
// 4. Loom frame and aggregation helpers
// ============================================================================
//
// children-data of a measure is a flat array of the public values of the
// nearest descendant motifs: frames `(type: "frame", kind, key, path, signal,
// sys)` for managed/compute(name)/data motifs, raw values for plain motifs.

/// `true` for a Loom frame dictionary.
///
/// -> bool
#let is-frame(x) = type(x) == dictionary and x.at("type", default: none) == "frame"

/// Signals of all children (frames unwrapped), `none` dropped.
///
/// -> array
#let signals(children) = {
  if children == none { return () }
  let out = ()
  for x in children {
    let v = if type(x) == dictionary and x.at("type", default: none) == "frame" { x.signal } else { x }
    if v != none { out.push(v) }
  }
  out
}

/// Signals of the child frames whose `kind` (the managed name) is `kind`
/// (a string or an array of strings). Raw (non-frame) values are skipped.
///
/// -> array
#let signals-of(children, kind) = {
  if children == none { return () }
  let kinds = if type(kind) == array { kind } else { (kind,) }
  let out = ()
  for x in children {
    if type(x) == dictionary and x.at("type", default: none) == "frame" and x.kind in kinds and x.signal != none {
      out.push(x.signal)
    }
  }
  out
}

/// Key-wise sum of dictionaries of numbers (`none` entries skipped), e.g. to
/// aggregate ingredient totals by name. Linear in the total number of keys.
///
/// -> dictionary
#let sum-merge(dicts) = {
  let out = (:)
  for d in dicts {
    if d == none { continue }
    for (k, v) in d { out.insert(k, out.at(k, default: 0) + v) }
  }
  out
}

/// Integer statistics over an array of ints (sorted once):
/// `(count, sum, min, max, mean, median)`; mean and the median of an even
/// count are rounded commercially. Empty input gives all zeros.
///
/// -> dictionary
#let stats(values) = {
  let n = values.len()
  if n == 0 { return (count: 0, sum: 0, min: 0, max: 0, mean: 0, median: 0) }
  let s = values.sorted()
  let total = s.sum()
  let h = calc.quo(n, 2)
  let median = if calc.odd(n) { s.at(h) } else { div-round(s.at(h - 1) + s.at(h), 2) }
  (count: n, sum: total, min: s.first(), max: s.last(), mean: div-round(total, n), median: median)
}

/// The `n` items with the largest numeric `key` (descending; ties keep
/// their original order).
///
/// -> array
#let top-n(items, n, key: x => x) = {
  let s = items.sorted(key: x => -key(x))
  s.slice(0, calc.min(n, s.len()))
}

/// Pass-through measure for providers built with `loom.motif.plain`:
/// forwards the children's public values unchanged, so a scope provider does
/// not drop the signals of its subtree. Use as `measure: pass-through`.
///
/// -> (array, none)
#let pass-through(ctx, children) = (children, none)


// ============================================================================
// 5. Deterministic German filler text
// ============================================================================
//
// Sentences are assembled from a vocabulary dictionary with the fields
//   subjects:   array of (article, noun), nominative singular
//   adjectives: weak-declension forms ending in "-e" (valid after der/die/das)
//   predicates: array of (finite verb, rest), rest may be ""
//   adverbials: adverbial phrases usable in the middle field or fronted
// Patterns: "Die geplante Umsetzung wird im Detail abgestimmt."
//           "Die geplante Umsetzung wird im laufenden Quartal im Detail abgestimmt."
//           "Im laufenden Quartal wird die geplante Umsetzung im Detail abgestimmt."

#let vocab-project = (
  subjects: (
    ("Die", "Umsetzung"), ("Der", "Aufwand"), ("Das", "Konzept"), ("Die", "Abnahme"),
    ("Der", "Zeitplan"), ("Das", "Teilprojekt"), ("Die", "Schnittstelle"), ("Der", "Leistungsumfang"),
    ("Die", "Dokumentation"), ("Das", "Pflichtenheft"), ("Die", "Qualitätssicherung"), ("Der", "Projektplan"),
    ("Die", "Inbetriebnahme"), ("Das", "Lastenheft"), ("Die", "Datenmigration"), ("Der", "Testlauf"),
    ("Die", "Schulung"), ("Das", "Berichtswesen"), ("Die", "Risikoanalyse"), ("Der", "Änderungsantrag"),
  ),
  adjectives: (
    "geplante", "technische", "vorläufige", "bisherige", "gesamte", "erforderliche", "aktuelle",
    "zusätzliche", "abgestimmte", "vereinbarte", "interne", "externe", "fachliche", "überarbeitete",
  ),
  predicates: (
    ("wird", "im Detail abgestimmt"), ("erfolgt", "in enger Abstimmung mit dem Auftraggeber"),
    ("bleibt", "unverändert"), ("wird", "schrittweise umgesetzt"), ("ist", "Bestandteil des Angebots"),
    ("richtet sich", "nach dem Leistungsverzeichnis"), ("wird", "gesondert dokumentiert"),
    ("setzt", "eine schriftliche Freigabe voraus"), ("ist", "mit dem Fachbereich abzustimmen"),
    ("wird", "nach Aufwand abgerechnet"), ("orientiert sich", "an den Vorgaben des Rahmenvertrags"),
    ("wird", "im Lenkungskreis vorgestellt"), ("ist", "in der Kalkulation berücksichtigt"),
    ("kann", "parallel bearbeitet werden"), ("muss", "vor der Abnahme abgeschlossen sein"),
    ("verzögert sich", ""),
  ),
  adverbials: (
    "gemäß Rahmenvertrag", "nach Rücksprache mit der Projektleitung", "im laufenden Quartal",
    "innerhalb der vereinbarten Frist", "vor Beginn der Arbeiten", "im Rahmen der Abnahme",
    "bis zum nächsten Meilenstein", "voraussichtlich", "zunächst", "in der Regel",
  ),
)

/// Uppercases the first character (grapheme cluster) of a string.
///
/// -> str
#let capitalize(s) = if s == "" { s } else {
  let f = s.first()
  upper(f) + s.slice(f.len())
}

/// One grammatical German filler sentence (about 5-12 words).
/// Always consumes exactly five numbers.
///
/// -> (int, str)
#let filler-sentence(state, vocab: vocab-project) = {
  let (s, subj) = rand-pick(state, vocab.subjects)
  let (s, adj) = rand-pick(s, vocab.adjectives)
  let (s, pred) = rand-pick(s, vocab.predicates)
  let (s, adv) = rand-pick(s, vocab.adverbials)
  let (s, pattern) = rand-int(s, 0, 9)
  let (article, noun) = subj
  let (fin, rest) = pred
  let tail = if rest == "" { "" } else { " " + rest }
  let text = if pattern < 4 {
    article + " " + adj + " " + noun + " " + fin + tail + "."
  } else if pattern < 7 {
    article + " " + adj + " " + noun + " " + fin + " " + adv + tail + "."
  } else {
    capitalize(adv) + " " + fin + " " + lower(article) + " " + adj + " " + noun + tail + "."
  }
  (s, text)
}

/// A paragraph of `sentences` filler sentences joined by spaces.
///
/// -> (int, str)
#let filler-paragraph(state, sentences: 3, vocab: vocab-project) = {
  let s = state
  let parts = ()
  for _ in range(sentences) {
    let (s2, t) = filler-sentence(s, vocab: vocab)
    s = s2
    parts.push(t)
  }
  (s, if parts.len() == 0 { "" } else { parts.join(" ") })
}


// ============================================================================
// 6. Knobs, layout wrappers and bench emission
// ============================================================================

/// Generic knob defaults; each generator overrides them with its own
/// `defaults` (06: num-elements 5000, depth 6; 07: num-elements 12000, depth 7).
#let knob-defaults = (
  seed: 42,
  num-elements: 500,
  motif-density: 0.45,
  max-depth: 5,
  measure-ratio: 0.6,
  draw-ratio: 0.6,
  motif-complexity: 1,
  wrapper-chain-max: 2,
  fixpoint-steps: 2,
)

#let _int-knobs = ("seed", "num-elements", "max-depth", "motif-complexity", "wrapper-chain-max", "fixpoint-steps")
#let _float-knobs = ("motif-density", "measure-ratio", "draw-ratio")

#let _parse-int(v) = {
  if type(v) == int { v } else if type(v) == float { int(calc.round(v)) } else if (
    v.contains(".") or v.contains("e") or v.contains("E")
  ) { int(calc.round(float(v))) } else { int(v) }
}

#let _parse-like(v, default) = {
  if type(default) == int { _parse-int(v) } else if type(default) == float { float(v) } else if type(default) == bool {
    if type(v) == bool { v } else { lower(str(v)) in ("true", "1", "yes") }
  } else { v }
}

/// Reads the benchmark knobs from `inputs` (usually `sys.inputs`, values are
/// strings; native ints/floats are accepted as well). Returns a dictionary
/// with exactly the keys of `knob-defaults + defaults`, so it can be spread
/// into `make-bench(loom, ..knobs)`.
/// - The nine standard knobs are parsed as int (seed, num-elements,
///   max-depth, motif-complexity, wrapper-chain-max, fixpoint-steps) or
///   float (motif-density, measure-ratio, draw-ratio); extra generator
///   knobs are parsed like the type of their default.
/// - Missing or empty inputs use the default.
/// - Values are clamped: ratios to [0, 1], num-elements >= 1,
///   max-depth >= 1, motif-complexity to 0..2, wrapper-chain-max >= 0,
///   fixpoint-steps >= 0.
///
/// -> dictionary
#let read-knobs(inputs, defaults: (:)) = {
  let d = knob-defaults + defaults
  let out = (:)
  for (k, v0) in d {
    let raw = inputs.at(k, default: none)
    let v = if raw == none or raw == "" { v0 } else if k in _int-knobs { _parse-int(raw) } else if k in _float-knobs {
      float(raw)
    } else { _parse-like(raw, v0) }
    if k in _int-knobs { v = _parse-int(v) }
    if k in _float-knobs { v = calc.clamp(float(v), 0.0, 1.0) }
    out.insert(k, v)
  }
  out.num-elements = calc.max(1, out.num-elements)
  out.max-depth = calc.max(1, out.max-depth)
  out.motif-complexity = calc.clamp(out.motif-complexity, 0, 2)
  out.wrapper-chain-max = calc.max(0, out.wrapper-chain-max)
  out.fixpoint-steps = calc.max(0, out.fixpoint-steps)
  out
}

/// The verification override `force-max-passes` from `inputs`
/// (int >= 1), or `none` when absent. Only verify_generators.py sets it.
///
/// -> int | none
#let forced-max-passes(inputs) = {
  let v = inputs.at("force-max-passes", default: none)
  if v == none or v == "" { none } else { calc.max(1, _parse-int(v)) }
}

/// Standard pass budget of a bench: `calc.max(20, fixpoint-steps + 10)`.
///
/// -> int
#let bench-max-passes(fixpoint-steps) = calc.max(20, fixpoint-steps + 10)

/// Block-level layout wrappers (all traversed by the engines via `body`).
#let block-wrappers = (
  c => block(inset: (left: 4pt), c),
  c => pad(left: 3pt, c),
  c => align(left, c),
  c => block(stroke: (left: 0.4pt + luma(190)), inset: (left: 4pt), c),
)

/// Inline layout wrappers (for values inside table cells or prose).
#let inline-wrappers = (
  c => box(inset: (x: 1pt), c),
  c => box(c),
  c => box(baseline: 0pt, c),
)

/// Wraps `body` in 0..`max` randomly chosen layout wrappers.
/// Consumes 1 + (number of wrappers) numbers when `max > 0`, none otherwise.
///
/// -> (int, content)
#let wrap-chain(state, body, max, inline: false) = {
  if max <= 0 { return (state, body) }
  let wrappers = if inline { inline-wrappers } else { block-wrappers }
  let (s, n) = rand-int(state, 0, max)
  let out = body
  for _ in range(n) {
    let (s2, w) = rand-pick(s, wrappers)
    s = s2
    out = w(out)
  }
  (s, out)
}

/// Page and text setup for bench documents: A4 portrait, 9 pt Libertinus
/// Serif (embedded in Typst), German hyphenation, page numbers.
/// Use as `show: bench-page` in render-bench, outside the weave call.
///
/// -> content
#let bench-page(body) = {
  set page(paper: "a4", margin: (x: 16mm, y: 18mm), numbering: "1")
  set text(font: "Libertinus Serif", size: 9pt, lang: "de")
  set par(justify: true)
  body
}

/// `handle-nonconvergence` callback for `weave`: emits
/// `metadata((iterations: n)) <bench-nonconverged>` when the engine reports
/// that the measure loop hit `max-passes` without converging.
///
/// -> content
#let nonconvergence-marker(ctx, iterations, last-payload, current-payload) = [#metadata((
    iterations: iterations,
  )) <bench-nonconverged>]

/// Emits the value the summary motif computed from the Loom data flow.
/// Call exactly once, from the summary's draw function.
///
/// -> content
#let emit-actual(actual) = [#metadata(actual) <bench-actual>]

/// Standard bench emission used by every `render-bench`:
///   weave(max-passes: .., injector: bench.injector,
///         handle-nonconvergence: nonconvergence-marker)[bench.doc]
///   metadata(bench.expected) <bench-expected>
/// `bench` is the result of `make-bench` (doc, injector, max-passes,
/// expected). `force-max-passes` (from `forced-max-passes(inputs)`) replaces
/// `bench.max-passes` when not `none`; `expected` is never changed.
///
/// -> content
#let emit-bench(weave, bench, force-max-passes: none) = {
  let mp = if force-max-passes == none { bench.max-passes } else { force-max-passes }
  weave(
    max-passes: mp,
    injector: bench.injector,
    handle-nonconvergence: nonconvergence-marker,
    bench.doc,
  )
  [#metadata(bench.expected) <bench-expected>]
}
