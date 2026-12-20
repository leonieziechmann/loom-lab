// ==============================================================================
//  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
//  Tag     : [loom-lib] [loom-v0.1.1 · angepasst]
//  Section : Abschnitt 6.3
//  KI      : Überwiegend von Hand geschrieben, mit leichter KI-Unterstützung.
// ==============================================================================
/*
 * ----------------------------------------------------------------------------
 * Project: Loom
 * File:    src/data/path.typ
 * Author:  Leonie Juna Ziechmann
 * Created: 2026-01-04
 * License: MIT
 * ----------------------------------------------------------------------------
 * Copyright (c) 2026 Leonie Juna Ziechmann. All rights reserved.
 * ----------------------------------------------------------------------------
 * Description:
 * Manages the component hierarchy path stored in the system context.
 * The path is a stack of `(kind, relative-id)` tuples that uniquely identifies
 * the current location in the component tree.
 * ----------------------------------------------------------------------------
 */

#import "../core/context.typ": get-system-field, set-system-fields


/// Retrieves the current path array from the context.
///
/// -> array<(str, int)>
#let get(
  /// -> dictionary
  ctx,
) = ctx.sys.at("path", default: ())

/// Pushes a new segment onto the path in place.
///
/// This creates a new context for a child component. It uses the `relative-id`
/// currently stored in the system context (which is set by the Engine loop)
/// to ensure sibling uniqueness.
///
/// -> dictionary
#let append(
  /// -> dictionary
  ctx,
  /// The kind of the new path segment (e.g., "row").
  /// -> str
  kind,
) = {
  let current-id = ctx.sys.at("relative-id", default: 0)
  ctx.sys.path.push((kind, current-id))
  ctx
}

/// Serializes the path into a unique string identifier.
///
/// Useful for generating HTML IDs, database keys, or debug logs.
///
/// # Example
/// `root(0)>section(0)>div(1)`
///
/// -> str
#let to-string(
  /// -> dictionary
  ctx,
  /// Separator between segments.
  /// -> str
  separator: ">",
) = {
  get(ctx).map(((k, i)) => k + "(" + str(i) + ")").join(separator)
}

/// Checks if the current path contains a specific component kind.
///
/// Useful for validation guards (e.g., "This component must be inside a 'row'").
///
/// -> bool
#let contains(
  /// -> dictionary
  ctx,
  /// One or more kinds to check for.
  /// -> ..str
  ..kind,
  /// If true, checks the entire path including the current tip.
  /// If false, checks only the ancestors (parents).
  /// -> bool
  include-current: true,
) = {
  let path = get(ctx)
  if not include-current and path.len() > 0 { let _ = path.pop() }
  let kinds = kind.pos()
  path.any(((k, _)) => k in kinds)
}

/// Retrieves the full tuple `(kind, id)` of the immediate parent.
///
/// -> (str, int) | none
#let parent(
  /// -> dictionary
  ctx,
) = {
  let path = get(ctx)
  path.at(-2, default: (none, none))
}

/// Retrieves just the "kind" string of the immediate parent.
///
/// -> str | none
#let parent-kind(
  /// -> dictionary
  ctx,
) = parent(ctx).at(0, default: none)

/// Checks if the immediate parent matches one of the provided kinds.
///
/// -> bool
#let parent-is(
  /// -> dictionary
  ctx,
  /// -> ..str
  ..kinds,
) = {
  parent-kind(ctx) in kinds.pos()
}

/// Returns the nesting depth (length of the path).
///
/// -> int
#let depth(
  /// -> dictionary
  ctx,
) = get(ctx).len()

/// Retrieves the full tuple `(kind, id)` of the current component (the tip of the path).
///
/// -> (str, int) | none
#let current(
  /// -> dictionary
  ctx,
) = get(ctx).last(default: none)

/// Retrieves just the "kind" string of the current component.
///
/// -> str | none
#let current-kind(
  /// -> dictionary
  ctx,
) = {
  let c = current(ctx)
  if c != none { c.at(0, default: none) } else { none }
}
