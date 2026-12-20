// ==============================================================================
//  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
//  Tag     : [engine] [neu]
//  Section : Abschnitt 5.4, Abschnitt 6.2
//  KI      : Überwiegend von Hand geschrieben, mit leichter KI-Unterstützung.
// ==============================================================================
/*
 * Engine: escalating (localized fixpoint evaluation with dirty tracking)
 *
 *   Phase 0  preprocess-tree(..., mode: "fold")
 *   Phase 1  Rounds over G_ind (kind-0 and kind-3 participants; kind-2 via complete):
 *              eval-fresh   : round 0 or while no local store exists
 *              eval-full    : inherited ctx changed & stores exist (or escalation=off)
 *              eval-partial : inherited ctx unchanged; skips clean subtrees, stops bubble-up
 *                             at first unchanged signal
 *   Phase 2  construct from final state tree (draw calls only)
 *
 * State entry: `(ctx, down, public, view, store, used, children, dirty[, er, sr, mr])`
 * Boxed per level in `metadata(...)` for memoization hashing.
 */
#import "../../loom/data/frame.typ"
#import "../../tracker.typ" as tracker
#import "../../pipeline/transducer.typ": preprocess-tree, prune-level, flatten-signals
#import "../../pipeline/state-tree.typ": eval-pruned

/// Phase 0 of this engine.
///
/// -> dictionary
#let preprocess(node, key) = preprocess-tree(node, key: key, mode: "fold")

/// Evaluates every participant of a level without previous state (round 0,
/// observers, and full rounds while the state tree holds no store, so there
/// is nothing to inject): the state-tree level evaluation, extended by the
/// recording of the stores and a full entry for every participant.
///
/// Returns `(signals, state, false, dirty)` (the shape of eval-partial):
/// `signals` is the flattened array of the publics (the payload at the root),
/// `state` the new state level, `dirty` whether a measure returned a store.
///
/// -> array
#let eval-fresh(
  /// G_ind level, or the complete body of a kind-3 entry.
  /// -> array
  level,
  /// Context inherited by the level.
  /// -> dictionary
  ctx,
  /// Round number (escalation-stats=true or escalation=off), or `none`.
  /// -> int | none
  round,
) = {
  let publics = ()
  let nested = false
  let states = ()
  let dirty = false
  let i = 0
  for node in level {
    if node == none or node.kind == 2 {
      states.push(none)
    } else {
      let c = if node.scope == none { ctx } else { tracker.eval-scope(node.scope, ctx) }
      c.sys.insert("relative-id", i)
      // The body (`children` of a kind-0 entry, the complete body `full` of a
      // kind-3 entry) is evaluated when it holds a participant; a body with
      // only kind-2 entries is left to the completion step.
      let work = node.kind == 3 or node.live
      if not work and node.lazy {
        for x in node.children {
          if x != none and x.kind == 3 { work = true; break }
        }
      }
      let (signals, children, _, children-dirty) = if work {
        eval-fresh(if node.kind == 0 { node.children } else { node.full }, c, round)
      } else {
        ((), none, false, false)
      }
      let e = if node.measure == none {
        (ctx: c, down: none, public: none, view: none, store: none, used: none, children: children, dirty: children-dirty)
      } else {
        let (public, view, ..rest) = tracker.eval-measure(node.measure, c, signals)
        if type(public) == dictionary and c.sys.at("debug", default: false) {
          public = frame.add-sys(public, (children: signals))
        }
        if public != none {
          publics.push(public)
          if type(public) == array { nested = true }
        }
        let store = if rest == () { none } else { rest.first() }
        (ctx: c, down: none, public: public, view: view, store: store, used: none, children: children, dirty: children-dirty or store != none)
      }
      if e.dirty { dirty = true }
      states.push(if round == none { e } else {
        (..e, er: round, sr: if node.scope != none { round } else { -1 }, mr: if node.measure != none { round } else { -1 })
      })
    }
    i += 1
  }
  (if nested { flatten-signals(publics) } else { publics }, metadata(states), false, dirty)
}

/// Evaluates every participant of a level whose inherited context changed,
/// with the stores of the previous round injected (a full round while the
/// state tree holds stores, or the subtree below a rescoped motif whose
/// children context changed).
///
/// Returns `(signals, state, false, dirty)` like eval-fresh; `dirty` is
/// whether a store changed.
///
/// -> array
#let eval-full(
  /// G_ind level, or the complete body of a kind-3 entry.
  /// -> array
  level,
  /// State level of the previous round.
  /// -> content
  old,
  /// Context inherited by the level.
  /// -> dictionary
  ctx,
  /// Round number (escalation-stats=true or escalation=off), or `none`.
  /// -> int | none
  round,
) = {
  let entries = old.value
  let publics = ()
  let nested = false
  let states = ()
  let dirty = false
  let i = 0
  for node in level {
    if node == none or node.kind == 2 {
      states.push(none)
    } else {
      let prev = entries.at(i)
      let store-in = prev.store
      // The own store is visible to scope, measure and draw of the motif but
      // not to its children: `down` is the children's context when a store
      // was injected (`none`: the same as `c`).
      let c = ctx
      if store-in != none { c.sys.insert("store", store-in) }
      if node.scope != none { c = tracker.eval-scope(node.scope, c) }
      c.sys.insert("relative-id", i)
      let down = if store-in == none { none } else {
        let d = c
        let _ = d.sys.remove("store", default: none)
        d
      }
      // The body as in eval-fresh.
      let work = node.kind == 3 or node.live
      if not work and node.lazy {
        for x in node.children {
          if x != none and x.kind == 3 { work = true; break }
        }
      }
      let (signals, children, _, children-dirty) = if not work {
        ((), none, false, false)
      } else {
        eval-full(if node.kind == 0 { node.children } else { node.full }, prev.children, if down == none { c } else { down }, round)
      }
      let e = if node.measure == none {
        (ctx: c, down: down, public: none, view: none, store: none, used: store-in, children: children, dirty: children-dirty)
      } else {
        let (public, view, ..rest) = tracker.eval-measure(node.measure, c, signals)
        if type(public) == dictionary and c.sys.at("debug", default: false) {
          public = frame.add-sys(public, (children: signals))
        }
        if public != none {
          publics.push(public)
          if type(public) == array { nested = true }
        }
        let store = if rest == () { none } else { rest.first() }
        (
          ctx: c,
          down: down,
          public: public,
          view: view,
          store: store,
          used: store-in,
          children: children,
          dirty: children-dirty or store != store-in,
        )
      }
      if e.dirty { dirty = true }
      states.push(if round == none { e } else {
        (..e, er: round, sr: if node.scope != none { round } else { -1 }, mr: if node.measure != none { round } else { -1 })
      })
    }
    i += 1
  }
  (if nested { flatten-signals(publics) } else { publics }, metadata(states), false, dirty)
}

/// Evaluates a level whose inherited context is unchanged (a partial round):
/// clean entries are reused, dirty ones evaluated again as far as needed.
///
/// Returns `(signals, state, changed, dirty)`: `changed` is true when
/// `track` is set and a public signal of the level changed (the parent must
/// measure again), `dirty` whether a store changed.
///
/// -> array
#let eval-partial(
  /// G_ind level, or the complete body of a kind-3 entry.
  /// -> array
  level,
  /// State level of the previous round.
  /// -> content
  old,
  /// Context inherited by the level (the same as in the previous round).
  /// -> dictionary
  ctx,
  /// Whether the caller needs to know if a public signal changed (the parent
  /// has a measure and was not rescoped).
  /// -> bool
  track,
  /// Round number (escalation-stats=true or escalation=off), or `none`.
  /// -> int | none
  round,
) = {
  let entries = old.value
  let publics = ()
  let nested = false
  let states = ()
  let changed = false
  let dirty = false
  let i = 0
  for node in level {
    if node == none or node.kind == 2 {
      states.push(none)
      i += 1
      continue
    }
    let prev = entries.at(i)
    if not prev.dirty {
      // Clean subtree: same inherited context and no store change in or
      // below it in the previous round, so its results are still valid.
      states.push(prev)
      let public = prev.public
      if public != none {
        publics.push(public)
        if type(public) == array { nested = true }
      }
    } else {
      // 1. Scope: again only when the own store changed (the inherited
      // context did not).
      let store-in = prev.store
      let rescope = store-in != prev.used
      let c = none
      let d = none
      let d-changed = false
      if rescope {
        c = ctx
        if store-in != none { c.sys.insert("store", store-in) }
        if node.scope != none { c = tracker.eval-scope(node.scope, c) }
        c.sys.insert("relative-id", i)
        d = c
        if store-in != none { let _ = d.sys.remove("store", default: none) }
        // A store that the scope does not pass down leaves the children clean.
        d-changed = d != (if prev.down == none { prev.ctx } else { prev.down })
      } else {
        c = prev.ctx
        d = if prev.down == none { c } else { prev.down }
      }

      // 2. Children (the body as in eval-fresh): a changed context reaches
      // every participant below, otherwise only the dirty subtrees are
      // evaluated.
      let work = node.kind == 3 or node.live
      if not work and node.lazy {
        for x in node.children {
          if x != none and x.kind == 3 { work = true; break }
        }
      }
      let body = if node.kind == 0 { node.children } else { node.full }
      let (signals, children, children-changed, children-dirty) = if not work {
        ((), none, false, false)
      } else if d-changed {
        eval-full(body, prev.children, d, round)
      } else {
        eval-partial(body, prev.children, d, not rescope and node.measure != none, round)
      }

      // 3. Measure: again when the motif was rescoped or a child signal
      // changed.
      let measured = node.measure != none and (rescope or children-changed)
      let public = none
      let view = none
      let store = none
      if measured {
        let (p, v, ..rest) = tracker.eval-measure(node.measure, c, signals)
        public = p
        view = v
        store = if rest == () { none } else { rest.first() }
        if type(public) == dictionary and c.sys.at("debug", default: false) {
          public = frame.add-sys(public, (children: signals))
        }
        // Bubble-up: the parent measures again only if the signal changed.
        if track and public != prev.public { changed = true }
      } else if node.measure != none {
        public = prev.public
        view = prev.view
        store = prev.store
      }
      if public != none {
        publics.push(public)
        if type(public) == array { nested = true }
      }

      let e = (
        ctx: c,
        down: if store-in == none { none } else { d },
        public: public,
        view: view,
        store: store,
        used: store-in,
        children: children,
        dirty: children-dirty or store != store-in,
      )
      if e.dirty { dirty = true }
      states.push(if round == none { e } else {
        (
          ..e,
          er: round,
          sr: if rescope and node.scope != none { round } else { prev.sr },
          mr: if measured { round } else { prev.mr },
        )
      })
    }
    i += 1
  }
  (if nested { flatten-signals(publics) } else { publics }, metadata(states), changed, dirty)
}

/// Completion step: evaluates the kind-2 entries below a level once, with
/// the context their parent hands to its children (`ctx` at the root: the
/// final context), and stores their entries. It follows the `lazy` flags
/// through kind-0 entries (`children`) and kind-3 entries (`full`), the round
/// participants; these draw, so they have full entries. The body of a kind-2
/// entry holds only kind-2 entries and is evaluated by eval-pruned.
///
/// -> content
#let complete(
  /// G_ind level (or the complete body of a kind-3 entry).
  /// -> array
  level,
  /// State level of `level` after the rounds.
  /// -> content | none
  state,
  /// Context inherited by the level.
  /// -> dictionary
  ctx,
) = {
  let entries = if state == none { (none,) * level.len() } else { state.value }
  let i = 0
  for node in level {
    if node != none {
      if node.kind == 2 {
        let c = if node.scope == none { ctx } else { tracker.eval-scope(node.scope, ctx) }
        c.sys.insert("relative-id", i)
        let children = if node.lazy { eval-pruned(node.children, c).at(1) } else { none }
        entries.at(i) = (ctx: c, public: none, view: none, children: children)
      } else if node.lazy {
        let e = entries.at(i)
        e.children = complete(
          if node.kind == 0 { node.children } else { node.full },
          e.children,
          if e.down == none { e.ctx } else { e.down },
        )
        entries.at(i) = e
      }
    }
    i += 1
  }
  metadata(entries)
}

/// Phase 2: builds the output from the folded skeleton and the state tree,
/// calling only draw. Kind-0/2/3 motifs take ctx, public and view from their
/// state entry; kind-1 motifs take the context their parent hands to its
/// children (`ctx`: `down` of a round participant, the context of a kind-2
/// entry, the final context at the root) plus an in-place relative-id. `ctx`
/// is only passed where a level holds kind-1 motifs (`k1`).
///
/// -> content
#let construct(
  /// Skeleton node.
  /// -> dictionary
  node,
  /// State level of the enclosing motif body (`none` if it has no entries).
  /// -> content | none
  state,
  /// Context the enclosing motif hands to its children, needed only by
  /// kind-1 motifs.
  /// -> dictionary | none
  ctx,
) = {
  let t = node.type
  if t == "container" {
    let outputs = ()
    for child in node.children { outputs.push(construct(child, state, ctx)) }
    return (node.assemble)(outputs)
  }
  if t == "inert" { return node.content }

  // Motif. Kind 1: context of the parent plus the relative-id, no entry.
  if node.kind == 1 {
    let c = ctx
    c.sys.insert("relative-id", node.rel-id)
    let body = if node.body.type == "inert" { node.body.content } else { construct(node.body, none, c) }
    if node.draw == none { return body }
    c.sys.insert("pass", "draw")
    return tracker.eval-draw(node.draw, c, none, none, body)
  }

  let e = state.value.at(node.rel-id)
  let body = if node.body.type == "inert" {
    node.body.content
  } else if not node.k1 {
    construct(node.body, e.children, none)
  } else {
    // The children inherit the context without the own store (kind-2
    // entries have no store and no `down`).
    construct(node.body, e.children, if node.kind == 2 or e.down == none { e.ctx } else { e.down })
  }
  if node.draw == none { return body }
  let c = e.ctx
  c.sys.insert("pass", "draw")
  tracker.eval-draw(node.draw, c, e.public, e.view, body)
}

/// Counts the round participants of a state tree (`motifs`), those evaluated
/// in `round` (`evaluated`, visits without a callback included) and the
/// scope and measure calls of that round. Needs the er/sr/mr fields (a round
/// number, so every participant has a full entry); call it before the
/// completion step.
///
/// -> dictionary
#let round-stats(state, round) = {
  let stats = (motifs: 0, evaluated: 0, scope: 0, measure: 0)
  if state == none { return stats }
  for e in state.value {
    if e == none { continue }
    let sub = round-stats(e.children, round)
    stats.motifs += 1 + sub.motifs
    stats.evaluated += int(e.er == round) + sub.evaluated
    stats.scope += int(e.sr == round) + sub.scope
    stats.measure += int(e.mr == round) + sub.measure
  }
  stats
}

/// Counts the kind-2 entries the completion step evaluated below a level and
/// their scope calls.
///
/// -> dictionary
#let completion-stats(level, state) = {
  let stats = (evaluated: 0, scope: 0)
  if state == none { return stats }
  let entries = state.value
  let i = 0
  for node in level {
    if node != none {
      if node.kind == 2 {
        stats.evaluated += 1
        if node.scope != none { stats.scope += 1 }
      }
      if node.lazy {
        let sub = completion-stats(if node.kind == 3 { node.full } else { node.children }, entries.at(i).children)
        stats.evaluated += sub.evaluated
        stats.scope += sub.scope
      }
    }
    i += 1
  }
  stats
}
