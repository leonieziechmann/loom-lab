// ==============================================================================
//  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
//  Tag     : [loom-lib] [loom-v0.1.1 · angepasst]
//  Section : Abschnitt 6.3
//  KI      : Überwiegend von Hand geschrieben, mit leichter KI-Unterstützung.
// ==============================================================================
/*
 * ----------------------------------------------------------------------------
 * Project: Loom
 * File:    src/data/frame.typ
 * Author:  Leonie Juna Ziechmann
 * Created: 2026-01-04
 * License: MIT
 * ----------------------------------------------------------------------------
 * Copyright (c) 2026 Leonie Juna Ziechmann. All rights reserved.
 * ----------------------------------------------------------------------------
 * Description:
 * Defines the standard data container (`frame`) used for inter-component
 * communication. Frames encapsulate the user's data (`signal`) with metadata
 * (`path`, `kind`, `key`).
 * ----------------------------------------------------------------------------
 */

#import "../lib/assert.typ": assert-types


/// Creates a new data frame.
///
/// Wraps a user-defined payload (`signal`) with identity metadata
/// (`path`, `kind`, `key`).
///
/// -> frame
#let new(
  /// The category of the component (e.g., "task", "ingredient")
  /// -> str
  kind: "node",
  /// The specific identifier (e.g., "backend-task").
  /// -> str | array | none
  key: none,
  /// The absolute path to the component in the hierarchy.
  /// -> path
  path: (),
  /// The user-defined data.
  /// -> any
  signal: none,
) = (
  type: "frame",
  kind: kind,
  key: key,
  path: path,
  signal: signal,
  sys: (:),
)

/// Checks if a dictionary is a valid Loom frame.
///
/// -> bool
#let is-frame(
  /// The value to check.
  /// -> any
  data,
) = {
  type(data) == dictionary and data.at("type", default: none) == "frame"
}

/// Merges additional system fields into an existing frame.
///
/// -> frame
#let add-sys(
  /// The target frame.
  /// -> frame
  frame,
  /// The system fields to merge.
  /// -> dictionary
  sys-ctx,
) = {
  let current-sys = frame.at("sys", default: (:))
  for (k, v) in sys-ctx {
    current-sys.insert(k, v)
  }
  frame.sys = current-sys
  frame
}

/// Overwrites the system fields of a frame.
///
/// -> frame
#let set-sys(
  /// The target frame.
  /// -> frame
  frame,
  /// The new system dictionary.
  /// -> dictionary
  sys-ctx,
) = {
  frame.sys = sys-ctx
  frame
}

/// Normalizes any input into a flat array of frames using an O(N) fast-path.
///
/// -> array<frame>
#let normalize(
  /// The raw data returned by a measure function or child.
  /// -> any
  data,
) = {
  if data == none {
    ()
  } else if type(data) != array {
    (data,)
  } else if data.all(x => type(x) != array and x != none) {
    data
  } else {
    data.flatten().filter(x => x != none)
  }
}
