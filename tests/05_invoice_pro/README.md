# Testdokument 05: Rechnungsvorlage invoice-pro

Herkunft: [`invoice-pro-src/`](invoice-pro-src) ist das Typst-Paket invoice-pro im Entwicklungsstand der Version 0.4.0, ein Paket der Autorin, das vor der Arbeit entstanden ist und Loom für seine Berechnungen nutzt. Es ist das einzige reale Dokument der Testsuite (Anhang D.2).

In der Bachelorarbeit geändert ist nur [`invoice-pro-src/loom-wrapper.typ`](invoice-pro-src/loom-wrapper.typ): Statt `@preview/loom:0.1.1` importiert er `../../../active_engine.typ`, damit die Vorlage mit jeder Engine übersetzt werden kann. Neu in der Arbeit ist [`main.typ`](main.typ), eine Rechnung nach DIN 5008 mit 25 Sprint-Paketen, Positionen und Rabatten (ohne ZUGFeRD).
