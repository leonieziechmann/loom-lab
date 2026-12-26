// ==============================================================================
//  Loom v3 Prototype · Typed Schemas (Validation, Debugging & Domain Isolation)
// ==============================================================================

/// Defines a typed motif schema.
///
/// Example:
///   `#let Item = schema("item", parents: ("line-items", "bundle"), gross: decimal, tax: dictionary)`
///
/// Field specs can be Typst types (`int`, `float`, `str`, `decimal`, `dictionary`,
/// `array`, `bool`, `content`), `"any"` / `none` (unrestricted), or an array of allowed types.
#let schema(name, parents: none, ..fields) = {
  let fspecs = fields.named()
  let out = (
    __schema: true,
    __name: name,
    __parents: if parents == none { none } else if type(parents) == array { parents } else { (parents,) },
    __fields: fspecs,
  )
  // Expose typed field handles: `Item.gross` -> `(__sfield: true, schema: "item", field: "gross")`
  for fname in fspecs.keys() {
    out.insert(fname, (__sfield: true, schema: name, field: fname))
  }
  out
}

#let schema-name(x) = {
  if x == none { return none }
  if type(x) == dictionary and x.at("__schema", default: false) { return x.__name }
  if type(x) == str { return x }
  panic("Expected a schema or kind string, got " + repr(x))
}

/// Validates a motif's `public` value against its declared `schema` (used in debug/validate mode).
#let validate-public(sch, pub) = {
  if sch == none or type(sch) != dictionary or not sch.at("__schema", default: false) { return () }
  if pub == none { return () }
  let errs = ()
  if type(pub) != dictionary {
    errs.push("Schema `" + sch.__name + "` expects dictionary public signal, got " + repr(type(pub)))
    return errs
  }
  for (fname, expected) in sch.__fields {
    if fname not in pub {
      errs.push("Schema `" + sch.__name + "` missing field `" + fname + "`")
      continue
    }
    let val = pub.at(fname)
    if expected == none or expected == "any" or val == none { continue }
    let actual-t = type(val)
    if type(expected) == array {
      if actual-t not in expected {
        errs.push("Schema `" + sch.__name + "." + fname + "` expected one of " + repr(expected) + ", got " + repr(actual-t))
      }
    } else if actual-t != expected {
      errs.push("Schema `" + sch.__name + "." + fname + "` expected " + repr(expected) + ", got " + repr(actual-t))
    }
  }
  errs
}
