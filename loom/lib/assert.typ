// ==============================================================================
//  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
//  Tag     : [loom-lib] [loom-v0.1.1 · angepasst]
//  Section : Abschnitt 6.3
//  KI      : Überwiegend von Hand geschrieben, mit leichter KI-Unterstützung.
// ==============================================================================
/*
 * ----------------------------------------------------------------------------
 * Project: Loom
 * File:    src/lib/assert.typ
 * Author:  Leonie Juna Ziechmann
 * Created: 2026-01-04
 * License: MIT
 * ----------------------------------------------------------------------------
 * Copyright (c) 2026 Leonie Juna Ziechmann. All rights reserved.
 * ----------------------------------------------------------------------------
 * Description:
 * Provides utility functions for strict type checking and runtime assertions.
 * Optimized with fast-path lazy error formatting to eliminate overhead.
 * ----------------------------------------------------------------------------
 */


/// Asserts that a value matches one of the provided types or specific values.
///
/// -> none
#let assert-types(
  /// The value to check
  /// -> any
  value,
  /// A variable list of allowed types (e.g., `int`, `str`) or specific allowed values (e.g., `none`, `auto`).
  /// -> ..type | any
  ..types,
) = {
  let allowed = types.pos()
  let t = type(value)
  if not (t in allowed or value in allowed) {
    let msg = (
      "Expected value of type ",
      allowed
        .filter(typ => type(typ) in (int, float, str, bool, type))
        .map(typ => {
          if type(typ) in (int, float, str, type) { "`" + str(typ) + "`" }
          if type(typ) == bool { if typ { "`true`" } else { "`false`" } }
        })
        .join(", ", last: " or "),
      " but got `",
      str(t),
      "`",
      if (t in (int, float, str)) { ("(" + str(value) + ")") },
      if (t == bool) { if value { "(true)" } else { "(false)" } },
    ).join()
    panic(msg)
  }
}
