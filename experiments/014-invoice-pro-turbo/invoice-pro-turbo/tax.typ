// Tiny tax module (supports dot-call syntax `tax.vat(7%)`, `tax.zero()`!)
#let vat(r) = {
  let d = if type(r) == ratio {
    let x = calc.round(decimal(float(r)), digits: 15)
    let s = str(x)
    if s.contains(".") { decimal(s.trim("0", at: end, repeat: true)) } else { x }
  } else { decimal(r) }
  (rate: d, category: "S", grounds: none)
}
#let zero(grounds: none) = (rate: decimal("0"), category: "Z", grounds: grounds)
#let outside-scope(grounds: none) = (rate: decimal("0"), category: "O", grounds: grounds)
#let exempt(grounds: none) = (rate: decimal("0"), category: "E", grounds: grounds)
