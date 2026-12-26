// ==============================================================================
//  Exp 013 · Real `invoice-pro-v3` Dev Mode Showcase (DIN-5008 + X-Ray + Report!)
// ==============================================================================
#import "invoice-pro-v3/lib.typ": *

#let xray-mode  = sys.inputs.at("xray", default: "gutter")
#let is-buggy   = sys.inputs.at("buggy", default: "false") == "true"
#let add-report = sys.inputs.at("report", default: "true") == "true"

#show: invoice.with(
  theme: themes.DIN-5008(form: "A"),
  locale: locale.de-de,
  date: datetime(year: 2026, month: 8, day: 15),
  mode: "dev",
  xray: xray-mode,
  report: add-report,
  xray-margins: (left: 25mm, right: 20mm, top: 20mm, bottom: 20mm),
  sender: (
    name: "Jane Doe Consulting",
    address: "Musterstraße 1",
    city: "12345 Musterstadt",
    tax-nr: "123/456/78901",
    vat-id: "DE123456789",
    extra: ("Tel": "+49 123 4567890", "E-Mail": "jane.doe@example.com"),
  ),
  recipient: (
    name: "Client Enterprise AG",
    address: "Kundenweg 5",
    city: "54321 Kundenstadt",
    vat-id: "DE987654321",
  ),
  invoice-nr: "2026-DEV-001",
)
#set text(10pt)

#if is-buggy {
  // Intentional User Bug #1: Item placed outside `#line-items[...]`!
  item("Verirrtes Express-Item", price: 95.00)
}

#line-items[
  #for sprint in range(4) [
    #bundle([Sprint Project Delivery #(sprint + 1)], unit: unit.flat)[
      #item([Sprint #(sprint + 1): Architecture & Analysis], price: 120.00, quantity: 4, unit: unit.h)
      #item([Sprint #(sprint + 1): Implementation & Testing], price: 95.00, quantity: 12, unit: unit.h)
      #discount([Sprint #(sprint + 1) Volume Discount (5%)], amount: 5%)
    ]
  ]

  #apply(tax: tax.vat(7%))[
    #item([Specialized Technical Literature], price: 199.50, quantity: 1, unit: unit.pcs)
  ]

  #item([Cloud Infrastructure], price: 450.00, quantity: 2, unit: unit.mo)
  #discount([Strategic Partnership Discount], amount: 150.00)

  #if is-buggy {
    // Intentional User Bug #2: `bank-details` accidentally nested inside `#line-items[...]`!
    bank-details(bank: "Musterbank AG", iban: "DE89370400440532013000", bic: "COBADEFFXXX")
  }
]

#payment-goal(days: 14)

#if not is-buggy {
  bank-details(bank: "Musterbank AG", iban: "DE89370400440532013000", bic: "COBADEFFXXX")
}

#signature()
