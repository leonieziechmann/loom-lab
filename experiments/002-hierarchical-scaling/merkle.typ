// Experiment 002: Hierarchical Merkle-Map & O(1) Memoized Box Equality
//
// Core Typst/comemo discovery (diag_s320_v2.py):
//   - Direct `meta_a == meta_b` is O(N) deep equality in Typst 0.15.0 (~72 ms / 2000 checks).
//   - `#let eq-box(a, b) = a == b` is O(1) via comemo's cached Content hash (~3.5 ms / 2000 checks = 1.7 us)!

/// O(1) memoized equality check on `metadata(...)` boxed values.
#let eq-box(a, b) = a == b

/// Reads an arbitrary-depth path `p` (array of strings) from `env`,
/// transparently unboxing any `metadata(...)` wrapper encountered along the way.
#let get-path(env, p, default: none) = {
  let cur = env
  for k in p {
    if type(cur) == content and cur.func() == metadata { cur = cur.value }
    if type(cur) != dictionary { return default }
    cur = cur.at(k, default: none)
    if cur == none { return default }
  }
  if type(cur) == content and cur.func() == metadata { cur.value } else { cur }
}

/// Projects `env` according to a compiled hierarchical watch-trie `trie`.
///
/// A compiled watch-trie is either:
///   - `none`  : watches nothing -> `(:)`
///   - `auto`  : watches everything -> `env`
///   - array of `(key, sub)` entries:
///       - `sub == none` : pass `env.at(key)` AS-IS (if it's a `metadata(...)` box,
///                         it stays boxed -> O(1) slice AND O(1) hash in comemo!)
///       - `sub == array`: descend into `env.at(key)` (unboxing `metadata` if needed)
///                         and project recursively.
#let project(env, trie) = {
  if trie == none { return (:) }
  if trie == auto { return env }
  let src = if type(env) == content and env.func() == metadata { env.value } else { env }
  if type(src) != dictionary { return (:) }
  let out = (:)
  for entry in trie {
    let k = entry.at(0)
    let x = src.at(k, default: none)
    if x == none { continue }
    let sub = entry.at(1)
    if sub == none {
      out.insert(k, x)
    } else {
      let part = project(x, sub)
      if part.len() > 0 { out.insert(k, part) }
    }
  }
  out
}

/// Hierarchical Merkle-diff of two trees `new-val` and `old-val` (which may contain
/// `metadata(...)` boxes at any level). Uses `eq-box` to skip identical boxed subtrees
/// in O(1), achieving O(k log N) diff time!
///
/// Returns a nested dict of changed paths (leaf value = `true`), or `(:)` if equal.
#let diff-merkle(new-val, old-val) = {
  let new-is-box = type(new-val) == content and new-val.func() == metadata
  let old-is-box = type(old-val) == content and old-val.func() == metadata
  if new-is-box and old-is-box {
    if eq-box(new-val, old-val) { return (:) }
  }
  let a = if new-is-box { new-val.value } else { new-val }
  let b = if old-is-box { old-val.value } else { old-val }
  if type(a) != dictionary or type(b) != dictionary {
    return if a == b { (:) } else { true }
  }
  let out = (:)
  for (k, av) in a {
    let bv = b.at(k, default: none)
    if bv == none {
      out.insert(k, true)
    } else {
      let d = diff-merkle(av, bv)
      if d == true or (type(d) == dictionary and d.len() > 0) {
        out.insert(k, d)
      }
    }
  }
  for (k, _) in b {
    if k not in a { out.insert(k, true) }
  }
  out
}

/// Checks in O(|changed|) whether a nested `changed` dict intersects a nested `watch` dict,
/// and returns ONLY the restricted sub-dict of `changed` that matched `watch` (or `none`
/// if disjoint). Because unrelated changes from sibling subtrees are stripped out, the
/// returned `sub-changed` stays 100% cache-stable for `comemo` across `typst watch` edits!
#let intersect-slice(changed, watch) = {
  if watch == auto or watch == true { return changed }
  if changed == true { return true }
  if type(changed) != dictionary or type(watch) != dictionary { return none }
  if changed.len() == 0 or watch.len() == 0 { return none }
  let out = (:)
  for (k, cv) in changed {
    let wv = watch.at(k, default: none)
    if wv == none { continue }
    if wv == true or cv == true {
      out.insert(k, cv)
    } else {
      let sub = intersect-slice(cv, wv)
      if sub != none { out.insert(k, sub) }
    }
  }
  if out.len() == 0 { none } else { out }
}
