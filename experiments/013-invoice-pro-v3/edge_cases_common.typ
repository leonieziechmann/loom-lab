// Shared Edge-Case Fixture Renderer: compiles identically with BOTH `invoice-pro-src` (v2)
// AND `invoice-pro-v3` (v3) to prove 100% SHA-256 bit-identical PDF & ZUGFeRD XML parity!

#let render-case(lib, case-name) = {
  let base-sender = (
    name: "Jane Doe Consulting",
    address: "Musterstraße 1",
    city: "12345 Musterstadt",
    tax-nr: "123/456/78901",
    vat-id: "DE123456789",
    contact: (name: "Jane Doe", phone: "+49 123 4567890", email: "jane.doe@example.com"),
  )
  let base-recipient = (
    name: "Client Enterprise AG",
    address: "Kundenweg 5",
    city: "54321 Kundenstadt",
    vat-id: "DE987654321",
    buyer-reference: "DE123456789-12345-12",
  )

  if case-name == "zugferd_en16931" {
    return (lib.invoice)(
      theme: (lib.themes.DIN-5008)(form: "A"),
      locale: lib.locale.de-de,
      zugferd: "en16931",
      date: datetime(year: 2026, month: 8, day: 15),
      sender: base-sender,
      recipient: base-recipient,
      invoice-nr: "2026-ZF-001",
      [
        #(lib.line-items)[
          #(lib.bundle)([Beratungspaket Q3], unit: lib.unit.flat)[
            #(lib.item)([Architektur-Review], price: 150.00, quantity: 6, unit: lib.unit.h)
            #(lib.item)([Performance-Audit], price: 140.00, quantity: 4, unit: lib.unit.h)
            #(lib.discount)([Paket-Rabatt], amount: 5%)
          ]
          #(lib.item)([Fachliteratur], price: 49.00, quantity: 2, tax: (lib.tax.vat)(7%), unit: lib.unit.pcs)
          #(lib.discount)([Treuerabatt], amount: 50.00)
        ]
        #(lib.payment-goal)(days: 14)
        #(lib.bank-details)(
          bank: "Musterbank AG",
          iban: "DE89370400440532013000",
          bic: "COBADEFFXXX",
        )
        #(lib.signature)()
      ],
    )
  }

  if case-name == "edge_full" {
    return (lib.invoice)(
      theme: (lib.themes.DIN-5008)(form: "A"),
      locale: lib.locale.de-de,
      tax-mode: "inclusive",
      date: datetime(year: 2026, month: 9, day: 1),
      sender: base-sender,
      recipient: base-recipient,
      invoice-nr: "2026-EDGE-002",
      [
        #(lib.line-items)[
          // Interleaved item -> nested bundle (mixed 19% + 7%!) -> item with inline modifier!
          #(lib.item)([Vorab-Analyse], price: 238.00, quantity: 1, unit: lib.unit.flat)
          #(lib.bundle)([Gesamt-Paket], unit: lib.unit.flat)[
            #(lib.bundle)([Unter-Paket Dev], unit: lib.unit.flat)[
              #(lib.item)([Core Engine], price: 119.00, quantity: 4, unit: lib.unit.h)
            ]
            #(lib.item)([Handbuch], price: 53.50, quantity: 2, tax: (lib.tax.vat)(7%), unit: lib.unit.pcs)
            #(lib.discount)([Mischsatz-Rabatt], amount: 30.00)
          ]
          #(lib.item)(
            [Support-Kontingent],
            price: 100.00,
            quantity: 3,
            unit: lib.unit.h,
            modifier: (lib.discount)([Frühbucher], amount: 10%),
          )
          #(lib.surcharge)([Express-Zuschlag], amount: 25.00)
        ]
        #(lib.payment-goal)(date: datetime(year: 2026, month: 9, day: 21))
        #(lib.bank-details)(
          bank: "Musterbank AG",
          iban: "DE89370400440532013000",
          bic: "COBADEFFXXX",
        )
        #(lib.signature)()
      ],
    )
  }

  if case-name == "small_biz" {
    return (lib.invoice)(
      theme: (lib.themes.DIN-5008)(form: "A"),
      locale: lib.locale.de-de,
      tax-exempt-small-biz: true,
      date: datetime(year: 2026, month: 10, day: 1),
      sender: base-sender,
      recipient: base-recipient,
      invoice-nr: "2026-KU-003",
      [
        #(lib.line-items)[
          #(lib.item)([Design-Entwurf], price: 320.00, quantity: 2, unit: lib.unit.flat)
          #(lib.item)([Typst-Template], price: 480.00, quantity: 1, unit: lib.unit.flat)
        ]
        #(lib.payment-goal)(days: 10)
        #(lib.signature)()
      ],
    )
  }

  panic("Unknown edge case: " + repr(case-name))
}
