// ==============================================================================
//  Shared Naive AST Extraction & Subtree Index (for Exp 008 UX Refinement)
// ==============================================================================

#let _seq-func = [].func()

#let tag-node(kind, id: none, payload: (:), body) = [
  #metadata((
    __ux2: true,
    kind: kind,
    id: id,
    payload: payload,
    body: body,
  ))<ux2-node>
]

#let _walk-extract(node, parent-nid, ancestors, nodes) = {
  if type(node) != content { return (nodes, ()) }
  let f = node.func()
  if f == metadata and node.has("label") and node.label == <ux2-node> {
    let v = node.value
    if type(v) == dictionary and v.at("__ux2", default: false) {
      let nid = nodes.len()
      nodes.push((
        nid: nid,
        kind: v.kind,
        id: v.id,
        parent: parent-nid,
        ancestors: ancestors, // nearest-first
        children: (),
        sub-end: nid,         // inclusive max nid in subtree (filled after body walk!)
        payload: v.payload,
      ))
      let next-anc = (nid,) + ancestors
      let (nodes2, child-nids) = _walk-extract(v.body, nid, next-anc, nodes)
      nodes2.at(nid).children = child-nids
      nodes2.at(nid).sub-end = nodes2.len() - 1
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
  if node.has("body")  { return _walk-extract(node.body, parent-nid, ancestors, nodes) }
  if node.has("child") { return _walk-extract(node.child, parent-nid, ancestors, nodes) }
  (nodes, ())
}

#let extract(doc) = {
  let (nodes, roots) = _walk-extract(doc, none, (), ())
  let by-id = (:)
  let by-kind = (:)
  let pos-in-kind = (:)

  for n in nodes {
    let k = n.kind
    let list = by-kind.at(k, default: ())
    pos-in-kind.insert(str(n.nid), list.len())
    list.push(n.nid)
    by-kind.insert(k, list)
    if n.id != none {
      by-id.insert(k + ":" + str(n.id), n.nid)
      if "*:" + str(n.id) not in by-id { by-id.insert("*:" + str(n.id), n.nid) }
    }
  }

  (nodes: nodes, roots: roots, by-id: by-id, by-kind: by-kind, pos-in-kind: pos-in-kind)
}

#let find-ancestor(tree, nid, kind) = {
  for aid in tree.nodes.at(nid).ancestors {
    if tree.nodes.at(aid).kind == kind { return aid }
  }
  none
}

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

#let _collect-all-desc(tree, child-nids, kind) = {
  let out = ()
  for cid in child-nids {
    let cn = tree.nodes.at(cid)
    if cn.kind == kind { out.push(cid) }
    out += _collect-all-desc(tree, cn.children, kind)
  }
  out
}

#let find-descendants(tree, nid, kind) = _collect-all-desc(tree, tree.nodes.at(nid).children, kind)

#let find-prev(tree, nid, kind, within: none) = {
  let scope-nid = if within != none { find-ancestor(tree, nid, within) } else { tree.nodes.at(nid).parent }
  let sibs = if scope-nid == none {
    _collect-scoped(tree, tree.roots, kind, none)
  } else {
    find-children(tree, scope-nid, kind, stop-at: none)
  }
  let idx = sibs.position(x => x == nid)
  if idx == none or idx == 0 { none } else { sibs.at(idx - 1) }
}

#let find-prev-doc(tree, nid, kind) = {
  let list = tree.by-kind.at(kind, default: ())
  if tree.nodes.at(nid).kind == kind {
    let idx = tree.pos-in-kind.at(str(nid))
    return if idx == 0 { none } else { list.at(idx - 1) }
  }
  let best = none
  for x in list { if x < nid { best = x } else { break } }
  best
}

#let find-by-id(tree, kind, id-val) = {
  if id-val == none { return none }
  let key = if kind == none { "*:" + str(id-val) } else { kind + ":" + str(id-val) }
  tree.by-id.at(key, default: none)
}

#let find-all(tree, kind) = tree.by-kind.at(kind, default: ())

#let find-first(tree, kind) = {
  let list = tree.by-kind.at(kind, default: ())
  if list.len() == 0 { none } else { list.at(0) }
}

/// True iff `candidate` lies inside `container`'s subtree (inclusive).
#let in-subtree(tree, container-nid, candidate-nid) = {
  let c = tree.nodes.at(container-nid)
  candidate-nid >= c.nid and candidate-nid <= c.sub-end
}

#let _walk-render(node, cursor, draw-fn) = {
  if type(node) != content { return (node, cursor) }
  let f = node.func()
  if f == metadata and node.has("label") and node.label == <ux2-node> {
    let v = node.value
    if type(v) == dictionary and v.at("__ux2", default: false) {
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
    if f == _seq-func { return (out.filter(x => x != none).join(), cur) }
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

#let render(doc, draw-fn) = _walk-render(doc, 0, draw-fn).at(0)
