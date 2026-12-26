// ==============================================================================
//  Shared Naive AST Extraction & Content Reconstruction (for UX Prototypes)
// ==============================================================================
// Focus: 100% clarity and correctness (zero comemo optimization).
// Every model uses the same <ux-node> metadata tag so all 4 engines handle
// arbitrary Typst layout wrappers (table, grid, block, align, styled, etc.).

#let _seq-func = [].func()

/// Wraps a node definition into Typst content with a `<ux-node>` metadata tag.
#let tag-node(kind, domain: auto, id: none, payload: (:), body) = [
  #metadata((
    __ux: true,
    kind: kind,
    domain: if domain == auto { kind } else { domain },
    id: id,
    payload: payload,
    body: body,
  ))<ux-node>
]

#let _walk-extract(node, parent-nid, ancestors, nodes) = {
  if type(node) != content { return (nodes, ()) }
  let f = node.func()
  if f == metadata and node.has("label") and node.label == <ux-node> {
    let v = node.value
    if type(v) == dictionary and v.at("__ux", default: false) {
      let nid = nodes.len()
      nodes.push((
        nid: nid,
        kind: v.kind,
        domain: v.domain,
        id: v.id,
        parent: parent-nid,
        ancestors: ancestors, // nearest-first: (parent, grandparent, ...)
        children: (),
        payload: v.payload,
      ))
      let next-anc = (nid,) + ancestors
      let (nodes2, child-nids) = _walk-extract(v.body, nid, next-anc, nodes)
      nodes2.at(nid).children = child-nids
      return (nodes2, (nid,))
    }
  }
  if node.has("children") {
    let cur = nodes
    let kids = ()
    for c in node.children {
      let (cur2, k) = _walk-extract(c, parent-nid, ancestors, cur)
      cur = cur2
      kids += k
    }
    return (cur, kids)
  }
  if node.has("body") {
    return _walk-extract(node.body, parent-nid, ancestors, nodes)
  }
  if node.has("child") {
    return _walk-extract(node.child, parent-nid, ancestors, nodes)
  }
  (nodes, ())
}

/// Extracts all `<ux-node>` entries in pre-order and builds fast lookup tables.
#let extract(doc) = {
  let (nodes, roots) = _walk-extract(doc, none, (), ())
  let by-id = (:)
  let by-kind = (:)
  let by-domain = (:)
  let pos-in-kind = (:)

  for n in nodes {
    let k = n.kind
    let list = by-kind.at(k, default: ())
    pos-in-kind.insert(str(n.nid), list.len())
    list.push(n.nid)
    by-kind.insert(k, list)

    let dom = n.domain
    let dlist = by-domain.at(dom, default: ())
    dlist.push(n.nid)
    by-domain.insert(dom, dlist)

    if n.id != none {
      by-id.insert(k + ":" + str(n.id), n.nid)
      if "*:" + str(n.id) not in by-id {
        by-id.insert("*:" + str(n.id), n.nid)
      }
    }
  }

  (
    nodes: nodes,
    roots: roots,
    by-id: by-id,
    by-kind: by-kind,
    by-domain: by-domain,
    pos-in-kind: pos-in-kind,
  )
}

// ------------------------------------------------------------------------------
// Structural Navigation Helpers (shared across engines)
// ------------------------------------------------------------------------------

/// Nearest ancestor of `nid` whose `kind` matches `kind` (string or array of strings).
#let find-ancestor(tree, nid, kind) = {
  let multi = type(kind) == array
  for aid in tree.nodes.at(nid).ancestors {
    let ak = tree.nodes.at(aid).kind
    if (multi and ak in kind) or (not multi and ak == kind) { return aid }
  }
  none
}

/// Nearest descendants of `nid` with `kind` (stops descending at `kind` or `stop-kind`).
#let _collect-scoped(tree, child-nids, kind, stop-kind) = {
  let out = ()
  for cid in child-nids {
    let cn = tree.nodes.at(cid)
    if cn.kind == kind {
      out.push(cid)
    } else if stop-kind != none and cn.kind == stop-kind {
      continue
    } else {
      out += _collect-scoped(tree, cn.children, kind, stop-kind)
    }
  }
  out
}

#let find-children(tree, nid, kind, stop-at: auto) = {
  let n = tree.nodes.at(nid)
  let stop = if stop-at == auto { n.kind } else { stop-at }
  _collect-scoped(tree, n.children, kind, stop)
}

/// All descendants of `nid` with `kind` anywhere in its subtree.
#let _collect-all-desc(tree, child-nids, kind) = {
  let out = ()
  for cid in child-nids {
    let cn = tree.nodes.at(cid)
    if cn.kind == kind { out.push(cid) }
    out += _collect-all-desc(tree, cn.children, kind)
  }
  out
}

#let find-descendants(tree, nid, kind) = {
  _collect-all-desc(tree, tree.nodes.at(nid).children, kind)
}

/// Preceding node of `kind` within the same parent (or nearest `within`-ancestor).
#let find-prev(tree, nid, kind, within: none) = {
  let scope-nid = if within != none {
    find-ancestor(tree, nid, within)
  } else {
    tree.nodes.at(nid).parent
  }
  let sibs = if scope-nid == none {
    _collect-scoped(tree, tree.roots, kind, none)
  } else {
    find-children(tree, scope-nid, kind, stop-at: none)
  }
  let idx = sibs.position(x => x == nid)
  if idx == none or idx == 0 { none } else { sibs.at(idx - 1) }
}

/// Preceding node of `kind` in global document order (crosses any container/package).
#let find-prev-doc(tree, nid, kind) = {
  let list = tree.by-kind.at(kind, default: ())
  let my-kind = tree.nodes.at(nid).kind
  if my-kind == kind {
    let idx = tree.pos-in-kind.at(str(nid))
    return if idx == 0 { none } else { list.at(idx - 1) }
  }
  let best = none
  for x in list {
    if x < nid { best = x } else { break }
  }
  best
}

/// Lookup by `(kind, id)` (or `kind: none` for global ID).
#let find-by-id(tree, kind, id-val) = {
  if id-val == none { return none }
  let key = if kind == none { "*:" + str(id-val) } else { kind + ":" + str(id-val) }
  tree.by-id.at(key, default: none)
}

/// All nodes of `kind` in document order.
#let find-all(tree, kind) = tree.by-kind.at(kind, default: ())

/// First node of `kind` in document order.
#let find-first(tree, kind) = {
  let list = tree.by-kind.at(kind, default: ())
  if list.len() == 0 { none } else { list.at(0) }
}

/// Projects `tree` to only nodes belonging to `domain` (or a set of kinds).
/// Foreign nodes in between become transparent!
#let project-domain(tree, domain) = {
  let dom-nids = tree.by-domain.at(domain, default: ())
  let in-dom = (:)
  for nid in dom-nids { in-dom.insert(str(nid), true) }

  let proj-nodes = (:)
  let roots = ()
  for nid in dom-nids {
    let n = tree.nodes.at(nid)
    let p = none
    for aid in n.ancestors {
      if str(aid) in in-dom { p = aid; break }
    }
    if p == none { roots.push(nid) }
    proj-nodes.insert(str(nid), (
      nid: nid,
      kind: n.kind,
      id: n.id,
      parent: p,
      children: (),
      data: n.payload.at("data", default: (:)),
    ))
  }
  for nid in dom-nids {
    let pn = proj-nodes.at(str(nid))
    if pn.parent != none {
      let pk = str(pn.parent)
      let par = proj-nodes.at(pk)
      par.children.push(nid)
      proj-nodes.insert(pk, par)
    }
  }

  let by-kind = (:)
  let by-id = (:)
  for nid in dom-nids {
    let pn = proj-nodes.at(str(nid))
    let kl = by-kind.at(pn.kind, default: ())
    kl.push(pn)
    by-kind.insert(pn.kind, kl)
    if pn.id != none {
      by-id.insert(pn.kind + ":" + str(pn.id), pn)
      if str(pn.id) not in by-id { by-id.insert(str(pn.id), pn) }
    }
  }

  (
    domain: domain,
    order: dom-nids.map(nid => proj-nodes.at(str(nid))),
    roots: roots.map(nid => proj-nodes.at(str(nid))),
    nodes: proj-nodes,
    by-kind: by-kind,
    by-id: by-id,
  )
}

// ------------------------------------------------------------------------------
// Content Reconstruction (Phase 2)
// ------------------------------------------------------------------------------

#let _walk-render(node, cursor, draw-fn) = {
  if type(node) != content { return (node, cursor) }
  let f = node.func()
  if f == metadata and node.has("label") and node.label == <ux-node> {
    let v = node.value
    if type(v) == dictionary and v.at("__ux", default: false) {
      let nid = cursor
      let (body-out, next-cur) = _walk-render(v.body, cursor + 1, draw-fn)
      return (draw-fn(nid, body-out), next-cur)
    }
  }
  if node.has("children") {
    let cur = cursor
    let out = ()
    for c in node.children {
      let (r, cur2) = _walk-render(c, cur, draw-fn)
      cur = cur2
      out.push(r)
    }
    if f == _seq-func {
      return (out.filter(x => x != none).join(), cur)
    }
    let args = node.fields()
    let _ = args.remove("children")
    return (f(..args, ..out), cur)
  }
  if node.has("body") {
    let (r, cur2) = _walk-render(node.body, cursor, draw-fn)
    let args = node.fields()
    let _ = args.remove("body")
    let pos = ()
    if "alignment" in args { pos.push(args.remove("alignment")) }
    if "angle" in args { pos.push(args.remove("angle")) }
    if "dest" in args { pos.push(args.remove("dest")) }
    if "count" in args { pos.push(args.remove("count")) }
    return (f(..pos, ..args, r), cur2)
  }
  if node.has("child") {
    let (r, cur2) = _walk-render(node.child, cursor, draw-fn)
    let args = node.fields()
    let _ = args.remove("child")
    let pos = ()
    if "styles" in args { pos.push(args.remove("styles")) }
    return (f(..args, r, ..pos), cur2)
  }
  (node, cursor)
}

/// Renders `doc` by invoking `draw-fn(nid, rendered-body)` for every `<ux-node>`.
#let render(doc, draw-fn) = _walk-render(doc, 0, draw-fn).at(0)
