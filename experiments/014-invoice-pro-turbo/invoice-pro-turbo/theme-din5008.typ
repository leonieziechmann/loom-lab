// ==============================================================================
//  invoice-pro-turbo · Real `@preview/letter-pro:3.0.0` DIN-5008 Theme Wrapper
// ==============================================================================
// Zero `Func::with`, zero unused `@preview/sepay`/`ibanator`/`rustycure` imports!

#import "@preview/letter-pro:3.0.0": (
  address-duobox, address-tribox, annotations-box, letter-generic,
  recipient-box, sender-box,
)
#import "core.typ": _fmt-date

#let make-din5008-document(
  form: "A",
  font: "Liberation Sans",
  hole-mark: true,
  folding-marks: true,
  margin: (:),
  footer: none,
) = (ctx, body) => {
  let loc = ctx.locale-box.value
  let format = "DIN-5008-" + form
  let subject = ctx.subject
  let sender = ctx.sender
  let recipient = ctx.recipient

  let m = (
    left: margin.at("left", default: 25mm),
    right: margin.at("right", default: 20mm),
    top: margin.at("top", default: 20mm),
    bottom: margin.at("bottom", default: 20mm),
  )

  set document(title: subject, author: sender.name, date: ctx.invoice-date)
  set text(font: font)

  let extras = sender.extra
  let header = pad(left: m.left, right: m.right, top: m.top, bottom: 5mm, {
    set text(10pt)
    grid(
      columns: (1fr, 1fr),
      subject,
      block(width: 100%, height: 5.5cm, {
        set align(right)
        if sender.name != none [#strong(sender.name) \ ]
        if sender.address != none [#sender.address \ ]
        if sender.city != none [#sender.city \ ]
        parbreak()
        if extras.len() > 0 {
          let ex-cells = ()
          for a in extras { ex-cells.push([#a.at(0):]); ex-cells.push(a.at(1)) }
          block(breakable: false, grid(
            columns: 2,
            align: (left + horizon, right + horizon),
            column-gutter: 0.4em,
            row-gutter: 0.75em,
            ..ex-cells,
          ))
        }
      }),
    )
  })

  let s-box = sender-box(name: sender.name-inline, [#sender.address-inline, #sender.city-inline])
  let r-box = recipient-box([#recipient.name \ #recipient.address \ #recipient.city])
  let addr-box = address-duobox(align(bottom, pad(bottom: 0.65em, s-box)), r-box)

  let args = (
    format: format,
    header: header,
    folding-marks: folding-marks,
    hole-mark: hole-mark,
    address-box: addr-box,
    reference-signs: ctx.references,
    margin: m,
  )
  if footer != none { args.insert("footer", footer) }

  letter-generic(..args)[
    #grid(
      columns: (1fr, auto),
      heading(subject),
      {
        if sender.city-name != none [#sender.city-name, ]
        strong(_fmt-date(ctx.invoice-date))
      },
    )
    #set text(hyphenate: true)
    #set par(justify: true)
    #body
  ]
}
