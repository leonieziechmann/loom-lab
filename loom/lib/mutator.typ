// ==============================================================================
//  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
//  Tag     : [loom-lib] [loom-v0.1.1 · angepasst]
//  Section : Abschnitt 6.3
//  KI      : Überwiegend von Hand geschrieben, mit leichter KI-Unterstützung.
// ==============================================================================
/*
 * ----------------------------------------------------------------------------
 * Project: Loom
 * File:    src/lib/mutator.typ
 * Author:  Leonie Juna Ziechmann
 * Created: 2026-01-04
 * License: MIT
 * ----------------------------------------------------------------------------
 * Copyright (c) 2026 Leonie Juna Ziechmann. All rights reserved.
 * ----------------------------------------------------------------------------
 * Description:
 * High-performance dictionary manipulation DSL.
 * Eliminates intermediate state wrapping and dictionary cloning.
 * ----------------------------------------------------------------------------
 */

#import "collection.typ"


/// Applies a sequence of operations to a target dictionary.
///
/// -> dictionary
#let batch(
  /// The initial dictionary to start with.
  /// -> dictionary
  target,
  /// An array of operation functions or nested arrays.
  /// -> array<function>
  ops,
) = {
  if ops == none { return if target == none { (:) } else { target } }
  let dict = if target == none { (:) } else { target }

  let op-list = if type(ops) == array { ops } else { (ops,) }
  for op in op-list {
    if op != none {
      if type(op) == array {
        for sub in op {
          if sub != none { dict = sub(dict) }
        }
      } else {
        dict = op(dict)
      }
    }
  }
  dict
}

#let _apply-at-path(dict, path, op) = {
  if path.len() == 0 { return op(dict) }
  let head = path.first()
  let tail = path.slice(1)
  let sub = dict.at(head, default: (:))
  let sub-dict = if type(sub) == dictionary { sub } else { (:) }
  dict.insert(head, _apply-at-path(sub-dict, tail, op))
  dict
}

/// Applies a set of operations to a nested dictionary under a specific key.
///
/// -> operation
#let nest(key, sub-ops) = (
  dict => {
    let curr = dict.at(key, default: (:))
    let sub-target = if type(curr) == dictionary { curr } else { (:) }
    dict.insert(key, batch(sub-target, sub-ops))
    dict
  },
)

/// Creates an operation to set a value for a specific key.
///
/// -> operation
#let put(
  ..path,
  key,
  value,
) = {
  let p = path.pos()
  if p.len() == 0 {
    (dict => { dict.insert(key, value); dict },)
  } else {
    (dict => _apply-at-path(dict, p, d => { d.insert(key, value); d }),)
  }
}

/// Creates an operation that sets a value only if the key does not currently exist.
///
/// -> operation
#let ensure(
  ..path,
  key,
  default,
) = {
  let p = path.pos()
  if p.len() == 0 {
    (dict => {
      if dict.at(key, default: none) == none {
        dict.insert(key, default)
      }
      dict
    },)
  } else {
    (dict => _apply-at-path(dict, p, d => {
      if d.at(key, default: none) == none {
        d.insert(key, default)
      }
      d
    }),)
  }
}

/// Creates an operation that sets a value, inheriting the previous one if `auto`.
///
/// -> operation
#let derive(
  ..path,
  key,
  value,
  default: none,
) = {
  let p = path.pos()
  if p.len() == 0 {
    (dict => {
      if value == auto {
        if dict.at(key, default: none) == none {
          dict.insert(key, default)
        }
      } else {
        dict.insert(key, value)
      }
      dict
    },)
  } else {
    (dict => _apply-at-path(dict, p, d => {
      if value == auto {
        if d.at(key, default: none) == none {
          d.insert(key, default)
        }
      } else {
        d.insert(key, value)
      }
      d
    }),)
  }
}

/// Creates an operation to transform an existing value using a callback function.
///
/// -> operation
#let update(
  ..path,
  key,
  fn,
) = {
  let p = path.pos()
  if p.len() == 0 {
    (dict => {
      if key in dict {
        dict.insert(key, fn(dict.at(key)))
      }
      dict
    },)
  } else {
    (dict => _apply-at-path(dict, p, d => {
      if key in d {
        d.insert(key, fn(d.at(key)))
      }
      d
    }),)
  }
}

/// Creates an operation to remove a key from the dictionary.
///
/// -> operation
#let remove(
  ..path,
  key,
) = {
  let p = path.pos()
  if p.len() == 0 {
    (dict => {
      let _ = dict.remove(key, default: none)
      dict
    },)
  } else {
    (dict => _apply-at-path(dict, p, d => {
      let _ = d.remove(key, default: none)
      d
    }),)
  }
}

/// Merges a dictionary shallowly into the current state.
///
/// -> operation
#let merge(
  ..path,
  other,
) = {
  let p = path.pos()
  if p.len() == 0 {
    (dict => {
      if other != none and type(other) == dictionary {
        for (k, v) in other { dict.insert(k, v) }
      }
      dict
    },)
  } else {
    (dict => _apply-at-path(dict, p, d => {
      if other != none and type(other) == dictionary {
        for (k, v) in other { d.insert(k, v) }
      }
      d
    }),)
  }
}

/// Merges a dictionary deeply into the current state.
///
/// -> operation
#let merge-deep(
  ..path,
  other,
) = {
  let p = path.pos()
  if p.len() == 0 {
    (dict => {
      if other != none and type(other) == dictionary {
        collection.merge-deep(dict, other)
      } else {
        dict
      }
    },)
  } else {
    (dict => _apply-at-path(dict, p, d => {
      if other != none and type(other) == dictionary {
        collection.merge-deep(d, other)
      } else {
        d
      }
    }),)
  }
}

/// Ensures that a dictionary structure exists deeply.
///
/// -> operation
#let ensure-deep(
  ..path,
  defaults,
) = {
  let _apply-defaults(target, defs) = {
    if target == none { return defs }
    if type(target) != dictionary or type(defs) != dictionary { return target }
    let res = target
    for (k, v) in defs {
      let t-val = res.at(k, default: none)
      res.insert(k, _apply-defaults(t-val, v))
    }
    res
  }

  let p = path.pos()
  if p.len() == 0 {
    (dict => _apply-defaults(dict, defaults),)
  } else {
    (dict => _apply-at-path(dict, p, d => _apply-defaults(d, defaults)),)
  }
}
