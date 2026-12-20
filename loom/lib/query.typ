// ==============================================================================
//  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
//  Tag     : [loom-lib] [loom-v0.1.1 · angepasst]
//  Section : Abschnitt 6.3
//  KI      : Überwiegend von Hand geschrieben, mit leichter KI-Unterstützung.
// ==============================================================================
/*
 * ----------------------------------------------------------------------------
 * Project: Loom
 * File:    src/lib/query.typ
 * Author:  Leonie Juna Ziechmann
 * Created: 2026-01-04
 * License: MIT
 * ----------------------------------------------------------------------------
 * Copyright (c) 2026 Leonie Juna Ziechmann. All rights reserved.
 * ----------------------------------------------------------------------------
 * Description:
 * Provides high-performance traversal and aggregation utilities for the
 * component data tree with fast-path early exits.
 * ----------------------------------------------------------------------------
 */

#import "assert.typ": assert-types
#import "collection.typ"
#import "../data/frame.typ": is-frame


/// Filters a list of children frames by kind.
///
/// -> array<frame>
#let select(
  /// The list of frames to search.
  /// -> array<frame>
  children,
  /// The component kind to match (e.g., "task").
  /// -> str
  kind,
) = {
  if children == none or children.len() == 0 { return () }
  let res = ()
  for c in children {
    if c != none and c.at("kind", default: none) == kind {
      res.push(c)
    }
  }
  res
}

/// Shorthand for `select` that returns the signals directly.
///
/// -> array
#let select-signals(
  /// -> array<frame>
  children,
  /// -> str
  kind,
) = {
  if children == none or children.len() == 0 { return () }
  let res = ()
  for c in children {
    if c != none and c.at("kind", default: none) == kind {
      let s = c.at("signal", default: none)
      if s != none { res.push(s) }
    }
  }
  res
}

/// Filters children using a custom predicate function.
///
/// -> array<frame>
#let where(
  /// -> array<frame>
  children,
  /// Function `frame => bool`.
  /// -> function
  predicate,
) = {
  if children == none or children.len() == 0 { return () }
  let res = ()
  for c in children {
    if c != none and predicate(c) {
      res.push(c)
    }
  }
  res
}

/// Shorthand for `where` that returns the signals directly.
///
/// -> array
#let where-signals(
  /// -> array<frame>
  children,
  /// -> function
  predicate,
) = {
  if children == none or children.len() == 0 { return () }
  let res = ()
  for c in children {
    if c != none and predicate(c) {
      let s = c.at("signal", default: none)
      if s != none { res.push(s) }
    }
  }
  res
}

/// Finds the first child of a specific kind (short-circuiting).
///
/// -> frame | none
#let find(
  /// -> array<frame>
  children,
  /// -> str
  kind,
  /// Value to return if not found.
  /// -> any
  default: none,
) = {
  if children == none or children.len() == 0 { return default }
  for c in children {
    if c != none and c.at("kind", default: none) == kind {
      return c
    }
  }
  return default
}

/// Shorthand for `find` that returns the signal directly (short-circuiting).
///
/// -> any
#let find-signal(
  /// -> array<frame>
  children,
  /// -> str
  kind,
  /// -> any
  default: none,
) = {
  if children == none or children.len() == 0 { return default }
  for c in children {
    if c != none and c.at("kind", default: none) == kind {
      let s = c.at("signal", default: default)
      return if s == none { default } else { s }
    }
  }
  return default
}

/// Recursively collects all descendants of a specific kind (or all if kind is none).
///
/// -> array<frame>
#let collect(
  /// The root list of frames.
  /// -> array<frame>
  children,
  /// The kind to filter by. If `none`, returns all nodes.
  /// -> str | none
  kind: none,
  /// Maximum recursion depth.
  /// -> int
  depth: 10,
) = {
  if depth <= 0 or children == none or children.len() == 0 { return () }

  let result = ()

  for node in children {
    if not is-frame(node) { continue }
    if kind == none or node.kind == kind { result.push(node) }

    let signal = node.signal
    if is-frame(signal) {
      result += collect((signal,), kind: kind, depth: depth - 1)
    } else if type(signal) == array {
      result += collect(signal, kind: kind, depth: depth - 1)
    } else if type(signal) == dictionary and "children" in signal {
      let sig-children = signal.children
      if is-frame(sig-children) {
        result += collect((sig-children,), kind: kind, depth: depth - 1)
      } else if type(sig-children) == array {
        result += collect(sig-children, kind: kind, depth: depth - 1)
      }
    }
  }

  return result
}

/// Shorthand for `collect` that returns the signals directly.
///
/// -> array
#let collect-signals(
  /// -> array<frame>
  children,
  /// -> str | none
  kind: none,
  /// -> int
  depth: 10,
) = {
  let nodes = collect(children, kind: kind, depth: depth)
  let res = ()
  for c in nodes {
    let s = c.at("signal", default: none)
    if s != none { res.push(s) }
  }
  res
}

/// Extracts a specific field from the signals of all children.
///
/// -> array
#let pluck(
  /// -> array<frame>
  children,
  /// The key to look for in `child.signal`.
  /// -> str
  key,
  /// -> any
  default: none,
) = {
  if children == none or children.len() == 0 { return () }
  let res = ()
  for c in children {
    if c != none {
      let s = c.at("signal", default: none)
      if type(s) == dictionary {
        res.push(s.at(key, default: default))
      } else {
        res.push(default)
      }
    }
  }
  res
}

/// Sums up a specific numeric field from the signals of all children.
///
/// -> int | float
#let sum-signals(
  /// -> array<frame>
  children,
  /// The key containing the number in `child.signal`.
  /// -> str
  key,
  /// -> int | float
  default: 0,
) = {
  if children == none or children.len() == 0 { return default }
  let sum = default
  for c in children {
    if c != none {
      let s = c.at("signal", default: none)
      if type(s) == dictionary {
        sum += s.at(key, default: default)
      }
    }
  }
  sum
}

/// Groups children by a specific value in their signal.
///
/// -> dictionary<str, array<frame>>
#let group-by(
  /// -> array<frame>
  children,
  /// The signal key to group by.
  /// -> str
  key,
) = {
  if children == none or children.len() == 0 { return (:) }
  let groups = (:)
  for child in children {
    if child == none { continue }
    let signal = child.at("signal", default: none)
    let group-key = if type(signal) == dictionary {
      str(signal.at(key, default: "other"))
    } else {
      "other"
    }

    let current = groups.at(group-key, default: ())
    current.push(child)
    groups.insert(group-key, current)
  }
  groups
}

/// Shorthand for `group-by` that returns arrays of signals instead of frames directly.
///
/// -> dictionary<str, array>
#let group-signals(
  /// -> array<frame>
  children,
  /// -> str
  key,
) = {
  if children == none or children.len() == 0 { return (:) }
  let groups = (:)
  for child in children {
    if child == none { continue }
    let signal = child.at("signal", default: none)
    if signal == none { continue }
    let group-key = if type(signal) == dictionary {
      str(signal.at(key, default: "other"))
    } else {
      "other"
    }

    let current = groups.at(group-key, default: ())
    current.push(signal)
    groups.insert(group-key, current)
  }
  groups
}

/// Aggregates data from a list of children using a reducer function.
///
/// -> any
#let fold(
  /// The list of frames.
  /// -> array<frame>
  children,
  /// Reducer `(accumulator, signal) => new_accumulator`.
  /// -> function
  fn,
  /// Initial value.
  /// -> any
  base,
) = {
  if children == none or children.len() == 0 { return base }
  let acc = base
  for c in children {
    if c != none {
      let s = c.at("signal", default: (:))
      acc = fn(acc, s)
    }
  }
  acc
}
