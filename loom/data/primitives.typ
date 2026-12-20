// ==============================================================================
//  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
//  Tag     : [loom-lib] [loom-v0.1.1 · angepasst]
//  Section : Abschnitt 5.3, Abschnitt 6.3
//  KI      : Überwiegend von Hand geschrieben, mit leichter KI-Unterstützung.
// ==============================================================================
/*
 * ----------------------------------------------------------------------------
 * Project: Loom
 * File:    src/data/primitives.typ
 * Author:  Leonie Juna Ziechmann
 * Created: 2026-01-04
 * License: MIT
 * ----------------------------------------------------------------------------
 * Copyright (c) 2026 Leonie Juna Ziechmann. All rights reserved.
 * ----------------------------------------------------------------------------
 * Description:
 * Defines the core constructor primitives for creating Loom components.
 * These functions wrap user-defined logic (measure, draw, scope) into the
 * standard metadata structure required by the Engine.
 * All optional phases default to `none` to enable maximal AST pruning.
 * ----------------------------------------------------------------------------
 */

#import "frame.typ"
#import "path.typ"


#let _motif-core(
  key,
  scope,
  measure,
  draw,
  body,
) = {
  [#metadata((
      type: "component",
      scope: scope,
      measure: measure,
      draw: draw,
      body: body,
    ))#key]
}


// --- Public API

/// The base primitive for creating a Loom component.
///
/// Wraps the provided functions in a metadata block labeled with `key`.
/// Optional parameters default to `none`.
///
/// -> content
#let motif(
  /// The namespace key used by the engine to identify this component.
  /// -> label
  key: <motif>,
  /// Function `ctx => ctx` or `none`. Modifies the context for children.
  /// -> function | none
  scope: none,
  /// Function `(ctx, children-data) => (public, view)` or `none`.
  /// Calculates data and prepares the view model.
  /// -> function | none
  measure: none,
  /// Function `(ctx, public, view, body) => content` or `none`.
  /// Renders the component.
  /// -> function | none
  draw: none,
  /// The content body of the component.
  /// -> content
  body,
) = {
  _motif-core(key, scope, measure, draw, body)
}

/// A "Managed" motif that automatically handles path tracking.
///
/// Unlike the raw `motif`, this primitive:
/// 1. Pushes its `name` to `sys.path` in the scope.
/// 2. Wraps the result of `measure` in a `frame` object containing the current path and key.
///
/// -> content
#let managed-motif(
  /// The specific name/kind of this component (e.g., "task", "section").
  /// -> str
  name,
  /// The namespace key.
  /// -> label
  key: <motif>,
  /// Function `ctx => ctx` or `none`.
  /// -> function | none
  scope: none,
  /// Function `(ctx, children-data) => (public, view)` or `none`.
  /// -> function | none
  measure: none,
  /// Function `(ctx, public, view, body) => content` or `none`.
  /// -> function | none
  draw: none,
  /// -> content
  body,
) = {
  let managed-scope = if scope == none {
    ctx => path.append(ctx, name)
  } else {
    ctx => scope(path.append(ctx, name))
  }

  let managed-measure = if measure == none {
    (ctx, ..rest) => {
      let p = path.get(ctx)
      (
        frame.new(
          kind: name,
          key: p.last(default: ()),
          path: p,
          signal: none,
        ),
        none,
      )
    }
  } else {
    (ctx, children-data) => {
      let res = measure(ctx, children-data)
      let (user-public, user-view) = if res == none { (none, none) } else { res }
      let p = path.get(ctx)
      (
        frame.new(
          kind: name,
          key: p.last(default: ()),
          path: p,
          signal: user-public,
        ),
        user-view,
      )
    }
  }

  _motif-core(key, managed-scope, managed-measure, draw, body)
}

/// A helper primitive for components that primarily calculate data.
///
/// It simplifies the `measure` signature to return only the public payload (`public`).
/// The view model and draw phase are automatically set to `none`.
///
/// -> content
#let compute-motif(
  /// The namespace key.
  /// -> label
  key: <motif>,
  /// If provided, creates a `managed-motif`. If `none`, creates a raw `motif`.
  /// -> str | none
  name: none,
  /// Function `ctx => ctx` or `none`.
  /// -> function | none
  scope: none,
  /// Function `(ctx, children-data) => public` or `none`.
  /// Note: Returns only the public payload.
  /// -> function | none
  measure: none,
  /// -> content
  body,
) = {
  let safe-measure = if measure == none {
    none
  } else {
    (ctx, children-data) => (measure(ctx, children-data), none)
  }

  if name == none {
    motif(key: key, scope: scope, measure: safe-measure, draw: none, body)
  } else {
    managed-motif(key: key, name, scope: scope, measure: safe-measure, draw: none, body)
  }
}

/// A specialized primitive for purely data-driven components (Leaves).
///
/// These components do not render anything (`body` is `none`, `draw` is `none`)
/// and are used solely to inject data (signals) into the system.
///
/// -> content
#let data-motif(
  /// The namespace key.
  /// -> label
  key: <motif>,
  /// The name/kind of the data node.
  /// -> str
  name,
  /// Function `ctx => ctx` or `none`.
  /// -> function | none
  scope: none,
  /// Function `ctx => public` or `none`.
  /// Note: Data motifs typically don't process children.
  /// -> function | none
  measure: none,
) = {
  let safe-measure = if measure == none {
    none
  } else {
    (ctx, ..rest) => measure(ctx)
  }

  compute-motif(
    key: key,
    name: name,
    scope: scope,
    measure: safe-measure,
    none,
  )
}

/// A specialized primitive for purely visual components.
///
/// These components participate in the layout/draw flow but do not emit signals or manage paths.
/// Their `measure` phase is set to `none`.
///
/// -> content
#let content-motif(
  /// The namespace key.
  /// -> label
  key: <motif>,
  /// Function `ctx => ctx` or `none`.
  /// -> function | none
  scope: none,
  /// Function `(ctx, body) => content` or `none`.
  /// -> function | none
  draw: none,
  /// Optional positional body argument
  /// -> ..content
  ..body,
) = {
  let custom-draw = if draw == none { none } else {
    (ctx, _, _, b) => draw(ctx, b)
  }

  motif(
    key: key,
    scope: scope,
    measure: none,
    draw: custom-draw,
    body.pos().first(default: none),
  )
}
