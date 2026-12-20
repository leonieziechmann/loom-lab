// ==============================================================================
//  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
//  Tag     : [loom-lib] [loom-v0.1.1 · angepasst]
//  Section : Abschnitt 6.3
//  KI      : Überwiegend von Hand geschrieben, mit leichter KI-Unterstützung.
// ==============================================================================
/*
 * ----------------------------------------------------------------------------
 * Project: Loom
 * File:    src/core/context.typ
 * Author:  Leonie Juna Ziechmann
 * Created: 2026-01-04
 * License: MIT
 * ----------------------------------------------------------------------------
 * Copyright (c) 2026 Leonie Juna Ziechmann. All rights reserved.
 * ----------------------------------------------------------------------------
 * Description:
 * Defines the Context structure, which holds the state propagated down the
 * component tree. Includes utilities for scoping variables and managing
 * system fields.
 * ----------------------------------------------------------------------------
 */

#import "../lib/assert.typ": assert-types


/// The base context used at the root of the Loom execution.
///
/// Contains the necessary `sys` structure to prevent initialization errors.
/// -> dictionary
#let empty-context = (
  sys: (
    path: (),
    debug: false,
    relative-id: 0,
    pass: "init",
  ),
)

/// Updates the context with new variables, respecting existing values if `auto` is passed.
///
/// This function is the core of Loom's "scope injection" mechanism. It allows
/// components to provide default values that can be overridden by parents.
///
/// Arguments must be passed as named arguments where the value is either:
/// 1. A tuple `(value, default_fallback)`
/// 2. A dictionary `(value: ..., default: ...)`
///
/// -> dictionary
#let scope(
  /// The current context.
  /// -> dictionary
  ctx,
  /// Named arguments representing the variables to inject.
  /// -> ..(array | dictionary)
  ..args,
) = {
  for (key, value-container) in args.named() {
    let (value, fallback) = if type(value-container) == dictionary {
      (value-container.at("value", default: auto), value-container.at("default", default: none))
    } else if type(value-container) == array {
      (value-container.at(0, default: auto), value-container.at(1, default: none))
    } else {
      (value-container, none)
    }

    if value != auto {
      ctx.insert(key, value)
    } else if not (key in ctx and ctx.at(key) != auto) {
      ctx.insert(key, fallback)
    }
  }
  ctx
}

/// Retrieves a value from the reserved `sys` namespace in the context.
///
/// -> any
#let get-system-field(
  /// -> dictionary
  ctx,
  /// -> str
  field,
  /// -> any
  default: none,
) = {
  let sys = ctx.at("sys", default: none)
  if sys == none { default } else { sys.at(field, default: default) }
}

/// Updates values in the reserved `sys` namespace.
///
/// Used by the Engine to track state (path, recursion depth, pass) without
/// polluting the user's variable scope.
///
/// -> dictionary
#let set-system-fields(
  /// -> dictionary
  ctx,
  /// -> ..any
  ..args,
) = {
  let sys = ctx.at("sys", default: (:))
  for (k, v) in args.named() {
    sys.insert(k, v)
  }
  ctx.insert("sys", sys)
  ctx
}
