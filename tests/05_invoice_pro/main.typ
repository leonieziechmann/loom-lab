// ==============================================================================
//  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
//  Tag     : [test] [neu]
//  Section : Anhang D.2
//  KI      : Überwiegend von Hand geschrieben, mit leichter KI-Unterstützung.
// ==============================================================================
#import "invoice-pro-src/lib.typ": *
#show: invoice.with(
  theme: themes.DIN-5008(form: "A"),
  locale: locale.de-de,
  zugferd: none,
  sender: (
    name: "Jane Doe Consulting",
    address: "Musterstraße 1",
    city: "12345 Musterstadt",
    tax-nr: "123/456/78901",
    vat-id: "DE123456789",
    contact: (
      name: "Jane Doe",
      phone: "+49 123 4567890",
      email: "jane.doe@example.com",
    ),
    extra: (
      "Tel": "+49 123 4567890",
      "E-Mail": "jane.doe@example.com",
    ),
  ),
  recipient: (
    name: "Client Enterprise AG",
    address: "Kundenweg 5",
    city: "54321 Kundenstadt",
    vat-id: "DE987654321",
    buyer-reference: "DE123456789-12345-12",
  ),
  invoice-nr: "2026-08-LARGE-001",
)
#set text(10pt)

#line-items[
  #for sprint in range(25) [
    #bundle(
      [Sprint Project Delivery #(sprint + 1)],
      date: (date(1, 2, 2026), date(28, 2, 2026)),
      unit: unit.flat,
    )[
      #item(
        [Sprint #(sprint + 1): Architecture & Analysis],
        price: 120.00,
        quantity: 8,
        unit: unit.h,
      )
      #item(
        [Sprint #(sprint + 1): Implementation & Testing],
        price: 95.00,
        quantity: 24,
        unit: unit.h,
      )
      #item(
        [Sprint #(sprint + 1): Code Review & QA],
        price: 110.00,
        quantity: 6,
        unit: unit.h,
      )
      #discount([Sprint #(sprint + 1) Volume Discount (5%)], amount: 5%)
    ]
  ]

  #apply(tax: tax.vat(7%))[
    #item(
      [Specialized Technical Literature (5 Volumes)],
      price: 199.50,
      quantity: 1,
      unit: unit.pcs,
    )
  ]

  #item(
    [Managed Cloud Cluster Infrastructure (Annual)],
    price: 450.00,
    quantity: 12,
    unit: unit.mo,
    date: datetime(year: 2026, month: 8, day: 14),
  )

  #item(
    [Domain & Security Certificates],
    total: 119.00,
    input-gross: true,
    unit: unit.flat,
  )

  #item(
    [Email Infrastructure Setup],
    price: 0,
    tax: tax.zero(),
    description: "Included baseline service as per SLA framework contract",
    unit: unit.flat,
  )

  #discount([Strategic Partnership Discount], amount: 250.00)
  #surcharge([Dedicated Support Engineer On-Call Fee], amount: 150.00)
]

#payment-goal(days: 14)

#signature()
