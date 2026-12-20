#!/usr/bin/env python3
# ==============================================================================
#  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
#  Tag     : [testsuite]
#  Section : Abschnitt 6.4, Anhang D.1/D.3
#  KI      : Primär mit KI-Unterstützung unter menschlicher Aufsicht erstellt.
# ==============================================================================
"""Prüft PDF-Parität zufälliger Dokumentbäume gegen current-release (Default: 50 Bäume; --nested: verschachtelte Motifs inkl. Observer).

Usage: python3 scripts/erweitert/random_trees.py [ENGINE] [--nested] [--seeds N] [--dump DIR]
"""
import argparse
import subprocess
import hashlib
import random
import sys
import os

# Code submission root, derived from this file's location (scripts/erweitert/)
ROOT_DIR = os.path.abspath(os.path.join(os.path.dirname(__file__), "../.."))


def engine_setup(engine):
    """setup.typ of an engine relative to ROOT_DIR: engines/<E>."""
    if os.path.isfile(os.path.join(ROOT_DIR, "engines", engine, "setup.typ")):
        return f"engines/{engine}/setup.typ"
    sys.exit(f"error: unknown engine {engine!r}")

def run_typst(code):
    proc = subprocess.run(
        # fixed creation date: otherwise two compiles in different seconds differ
        ['typst', 'compile', '--root', ROOT_DIR, '--ignore-system-fonts', '--creation-timestamp', '1700000000', '-f', 'pdf', '-', '-'],
        input=code.encode('utf-8'),
        capture_output=True
    )
    if proc.returncode != 0:
        return None, proc.stderr.decode('utf-8')
    pdf_bytes = proc.stdout
    sha = hashlib.sha256(pdf_bytes).hexdigest()
    return sha, ""

def generate_random_tree(rng, depth, max_depth, node_id_counter):
    """Return a random tree as a Typst code expression (without a leading `#`).

    Children inside content blocks get a `#` so that they are evaluated as code;
    children of grid/stack are comma-separated arguments.
    """
    node_id_counter[0] += 1
    nid = node_id_counter[0]

    # Leaf or max depth reached
    if depth >= max_depth or rng.random() < 0.25:
        kind = rng.choice(["plain", "managed", "static", "compute", "content_only"])
        if kind == "plain":
            return f'plain[Text leaf {nid}]'
        elif kind == "managed":
            v = rng.randint(1, 100)
            # draw also reads the injected state, so the output depends on the fixpoint
            return (f'managed("m{nid}", measure: (ctx, c) => ((id: "{nid}", val: {v}), (val: {v})), '
                    f'draw: (ctx, p, v, b) => block(stroke: 0.5pt + blue, inset: 2pt)'
                    f'[M{nid}: #v.val (#ctx.at("state", default: (:)).len())], none)')
        elif kind == "static":
            return f'static-motif[Static node {nid}]'
        elif kind == "compute":
            val = ('c.map(x => if type(x) == dictionary and type(x.at("signal", default: none)) == dictionary '
                   '{ x.signal.at("val", default: 1) } else { 1 }).sum(default: 0)')
            return f'compute(name: "c{nid}", measure: (ctx, c) => (sum: {val}), none)'
        else:
            return f'[Content text {nid} *bold* _italic_]'

    # Container or wrapper
    node_type = rng.choice(["sequence", "grid", "stack", "block_wrap", "align_wrap", "styled_wrap"])
    num_children = rng.randint(2, 4) if node_type in ("sequence", "grid", "stack") else 1
    children = [generate_random_tree(rng, depth + 1, max_depth, node_id_counter) for _ in range(num_children)]
    markup = "\n".join("#" + c for c in children)  # children inside a content block
    args = ",\n".join(children)                     # children as positional arguments

    if node_type == "sequence":
        return f'[\n{markup}\n]'
    elif node_type == "grid":
        cols = rng.choice(["(1fr, 1fr)", "(1fr, 2fr)", "(auto, 1fr)"])
        return f'grid(columns: {cols}, gutter: 4pt,\n{args}\n)'
    elif node_type == "stack":
        return f'stack(dir: ttb, spacing: 3pt,\n{args}\n)'
    elif node_type == "block_wrap":
        return f'block(stroke: 0.5pt + red, inset: 3pt, radius: 2pt)[\n{markup}\n]'
    elif node_type == "align_wrap":
        align_pos = rng.choice(["center", "right", "left", "top + left"])
        return f'align({align_pos})[\n{markup}\n]'
    else:  # styled_wrap
        return f'text(fill: rgb("102030"), size: 9pt)[\n{markup}\n]'

def create_fuzz_document(engine_pkg, key_name, seed, max_depth=5):
    rng = random.Random(seed)
    counter = [0]
    tree = generate_random_tree(rng, 0, max_depth, counter)

    code = f"""
#import "{engine_setup(engine_pkg)}": construct-loom
#let loom = construct-loom(<{key_name}>)
#let weave = loom.weave
#let plain = loom.motif.plain
#let managed = loom.motif.managed
#let compute = loom.motif.compute
#let static-motif = loom.prebuild-motif.static

#let doc = weave(
  max-passes: 3,
  injector: (ctx, payload) => {{
    let s = (:)
    if payload != none {{
      for item in payload {{
        if type(item) == dictionary and "signal" in item and type(item.signal) == dictionary and "id" in item.signal {{
          s.insert(item.signal.id, item.signal.val)
        }}
      }}
    }}
    (state: s)
  }}
)[
#{tree}
]

#set page(width: 300pt, height: auto, margin: 10pt)
#doc
"""
    return code


# ----------------------------------------------------------------------------
# Nested mode (--nested)
# ----------------------------------------------------------------------------

# Motif constructors of the nested documents. `n` is the node id (a string),
# the other arguments are constants drawn by the generator. Every measuring
# motif publishes (id, val); the injector collects the values of the top-level
# signals into ctx.state, and G(ctx) (their sum) feeds the measures again, so
# the payload needs a few passes (counters with cap 99 never converge within
# max-passes). Nothing path- or pass-dependent is rendered.
NESTED_PRELUDE = r"""
#let V(x) = if type(x) == dictionary and type(x.at("signal", default: none)) == dictionary { x.signal.at("val", default: 0) } else { 0 }
#let SUM(c) = c.map(V).sum(default: 0)
#let ST(ctx) = ctx.at("state", default: (:))
#let G(ctx) = ST(ctx).values().sum(default: 0)
#let TAG(ctx) = ctx.at("tag", default: "-")
#let NCH(p) = if type(p) == dictionary { p.at("sys", default: (:)).at("children", default: ()).len() } else { "-" }
#let tagger(n) = ctx => { ctx.insert("tag", TAG(ctx) + "/" + n + ":" + str(calc.min(G(ctx), 999))); ctx }
// leaves
#let ml(n, v, cap) = managed("m" + n,
  measure: (ctx, c) => { let s = v + calc.min(G(ctx), cap); ((id: "m" + n, val: s), (val: s)) },
  draw: (ctx, p, vw, b) => box(stroke: 0.5pt + blue, inset: 2pt)[M#n: #vw.val (#ST(ctx).len()) #TAG(ctx) #NCH(p)], none)
#let dl(n, v, cap) = data("d" + n, measure: ctx => (id: "d" + n, val: v + calc.min(G(ctx), cap)))
#let cl(n) = compute(name: "c" + n, measure: (ctx, c) => (sum: SUM(c)), none)
#let ctr(n, cap) = managed("k" + n,
  measure: (ctx, c) => { let s = calc.min(ST(ctx).at("k" + n, default: 0) + 1, cap); ((id: "k" + n, val: s), s) },
  draw: (ctx, p, vw, b) => [K#n=#vw], none)
#let ctr-nodraw(n, cap) = managed("k" + n,
  measure: (ctx, c) => { let s = calc.min(ST(ctx).at("k" + n, default: 0) + 1, cap); ((id: "k" + n, val: s), s) }, none)
#let rd(n) = cmotif(draw: (ctx, b) => [R#n #TAG(ctx) #G(ctx)], none)
#let srd(n) = cmotif(scope: tagger(n), draw: (ctx, b) => [S#n #TAG(ctx)], none)
// motifs with a body
#let wm(n, v, cap, body) = managed("w" + n,
  measure: (ctx, c) => { let s = v + SUM(c) + calc.min(G(ctx), cap); ((id: "w" + n, val: s), (s: s, k: c.len())) },
  draw: (ctx, p, vw, b) => block(stroke: 0.5pt + green, inset: 2pt)[W#n=#vw.s/#vw.k #TAG(ctx) #NCH(p) #b], body)
#let wms(n, v, cap, body) = managed("x" + n, scope: tagger(n),
  measure: (ctx, c) => { let s = v + SUM(c) + calc.min(G(ctx), cap); ((id: "x" + n, val: s), (s: s, k: c.len())) },
  draw: (ctx, p, vw, b) => block(stroke: 0.5pt + olive, inset: 2pt)[X#n=#vw.s/#vw.k #TAG(ctx) #b], body)
#let mq(n, v, body) = compute(name: "q" + n, measure: (ctx, c) => (id: "q" + n, val: v + SUM(c)), body)
// array publics: the signals of the children plus an own one, flattened by the engine
#let ar(n, v, body) = plain(
  measure: (ctx, c) => ((c, (signal: (id: "a" + n, val: v + SUM(c)))), none),
  draw: (ctx, p, vw, b) => block(stroke: 0.5pt + gray, inset: 2pt)[AR#n #p.len() #SUM(p.flatten()) #b], body)
#let bx(n, body) = cmotif(draw: (ctx, b) => block(stroke: 0.5pt + red, inset: 2pt)[B#n #TAG(ctx) #G(ctx) #b], body)
#let sbx(n, body) = cmotif(scope: tagger(n),
  draw: (ctx, b) => block(stroke: 0.5pt + purple, inset: 2pt)[SB#n #TAG(ctx) #b], body)
#let scoper(n, body) = plain(scope: tagger(n), body)
#let passthru(body) = plain(body)
#let INJ = (ctx, payload) => {
  let s = (:)
  if payload != none {
    for item in payload {
      if type(item) == dictionary and "signal" in item and type(item.signal) == dictionary and "id" in item.signal {
        s.insert(item.signal.id, item.signal.val)
      }
    }
  }
  (state: s)
}
#let NC(ctx, it, last, cur) = [NC #it: #last.len()/#cur.len() #SUM(last)/#SUM(cur) g#G(ctx)]
"""


def generate_nested_tree(rng, depth, max_depth, counter):
    """A random tree with nested motifs (see --nested), as a Typst code expression."""
    counter[0] += 1
    n = str(counter[0])

    if depth >= max_depth or rng.random() < 0.2:
        kind = rng.choice(["plain", "managed", "static", "compute", "content_only", "data", "reader",
                           "sreader", "counter"])
        if kind == "plain":
            return f'plain[Text leaf {n}]'
        if kind == "managed":
            return f'ml("{n}", {rng.randint(1, 100)}, {rng.randint(0, 6)})'
        if kind == "static":
            return f'static-motif[Static node {n}]'
        if kind == "compute":
            return f'cl("{n}")'
        if kind == "content_only":
            return f'[Content text {n} *bold* _italic_]'
        if kind == "data":
            return f'dl("{n}", {rng.randint(1, 50)}, {rng.randint(0, 6)})'
        if kind == "reader":
            return f'rd("{n}")'
        if kind == "sreader":
            return f'srd("{n}")'
        return f'ctr("{n}", {rng.randint(1, 4)})'

    if rng.random() < 0.5:
        # A motif with a body
        kind = rng.choice(["wm", "wms", "mq", "box", "sbox", "scoper", "pass", "apply", "arr", "debug"])
        body = generate_nested_tree(rng, depth + 1, max_depth, counter)
        if kind == "arr":
            return f'ar("{n}", {rng.randint(1, 30)}, {body})'
        if kind == "debug":
            # prebuilt debug motif: its public is the array of its children's signals
            return f'debug(display: false, {body})'
        if kind == "wm":
            return f'wm("{n}", {rng.randint(1, 30)}, {rng.randint(0, 6)}, {body})'
        if kind == "wms":
            return f'wms("{n}", {rng.randint(1, 30)}, {rng.randint(0, 6)}, {body})'
        if kind == "mq":
            return f'mq("{n}", {rng.randint(1, 30)}, {body})'
        if kind == "box":
            return f'bx("{n}", {body})'
        if kind == "sbox":
            return f'sbx("{n}", {body})'
        if kind == "scoper":
            return f'scoper("{n}", {body})'
        if kind == "pass":
            return f'passthru({body})'
        return f'apply(tag: "a{n}", {body})'

    node_type = rng.choice(["sequence", "grid", "stack", "block_wrap", "align_wrap", "styled_wrap"])
    num_children = rng.randint(2, 3) if node_type in ("sequence", "grid", "stack") else 1
    children = [generate_nested_tree(rng, depth + 1, max_depth, counter) for _ in range(num_children)]
    markup = " ".join("#" + c for c in children)
    args = ", ".join(children)
    if node_type == "sequence":
        return f'[{markup}]'
    if node_type == "grid":
        cols = rng.choice(["(1fr, 1fr)", "(1fr, 2fr)", "(auto, 1fr)"])
        return f'grid(columns: {cols}, gutter: 4pt, {args})'
    if node_type == "stack":
        return f'stack(dir: ttb, spacing: 3pt, {args})'
    if node_type == "block_wrap":
        return f'block(stroke: 0.5pt + red, inset: 3pt, radius: 2pt)[{markup}]'
    if node_type == "align_wrap":
        return f'align({rng.choice(["center", "right", "left", "top + left"])})[{markup}]'
    return f'text(fill: rgb("102030"), size: 9pt)[{markup}]'


def nested_spec(seed):
    """Everything random about a nested document, drawn once per seed so that
    all engines get the same document."""
    rng = random.Random(f"loom-nested-fuzz:{seed}")
    counter = [0]
    spec = {
        "max_passes": rng.randint(1, 6),
        "debug": rng.random() < 0.3,
        "observers": [],
    }
    providers = []
    for _ in range(rng.randint(0, 2)):
        counter[0] += 1
        n = str(counter[0])
        kind = rng.choice(["data", "counter", "mq"])
        if kind == "data":
            providers.append(f'dl("{n}", {rng.randint(1, 50)}, {rng.randint(0, 6)})')
        elif kind == "counter":
            providers.append(f'ctr-nodraw("{n}", {rng.randint(1, 4)})')
        else:
            body = generate_nested_tree(rng, 2, 3, counter)
            providers.append(f'mq("{n}", {rng.randint(1, 30)}, {body})')
    with_observers = rng.random() < 0.35
    if with_observers and rng.random() < 0.5:
        counter[0] += 1
        providers.append(f'ctr("{counter[0]}", 99)')  # never converges
    tree = generate_nested_tree(rng, 0, 3 + seed % 4, counter)
    spec["director"] = "[" + " ".join("#" + p for p in providers + [tree]) + "]"
    if with_observers:
        spec["observers"] = [generate_nested_tree(rng, 1, 3, counter) for _ in range(rng.randint(1, 2))]
    return spec


def create_nested_document(engine_pkg, key_name, spec, emulate=False):
    """The document of a nested spec. With observers, `emulate` weaves them
    inside the director (the reference for current-release, see --nested)."""
    head = f"""
#import "{engine_setup(engine_pkg)}": construct-loom
#let loom = construct-loom(<{key_name}>)
#let weave = loom.weave
#let plain = loom.motif.plain
#let managed = loom.motif.managed
#let compute = loom.motif.compute
#let data = loom.motif.data
#let cmotif = loom.motif.content
#let static-motif = loom.prebuild-motif.static
#let apply = loom.prebuild-motif.apply
#let debug = loom.prebuild-motif.debug
"""
    args = (f'max-passes: {spec["max_passes"]}, debug: {"true" if spec["debug"] else "false"}, '
            f'injector: INJ, handle-nonconvergence: NC')
    director = spec["director"]  # a content block expression (code mode)
    observers = spec["observers"]
    if not observers:
        body = f"#weave({args}, {director})\n"
    elif emulate:
        cut = "".join(f"#cmotif(draw: (ctx, b) => b, {o})" for o in observers)
        body = f"#let r = (director: weave({args}, [#{director}{cut}]), observer: ())\n"
        body += "#if type(r) == dictionary { r.director; r.observer.join() } else { r }\n"
    else:
        body = f"#let r = weave({args}, observer: ({', '.join(observers)},), {director})\n"
        body += "#if type(r) == dictionary { r.director; r.observer.join() } else { r }\n"
    return head + NESTED_PRELUDE + "\n#set page(width: 300pt, height: auto, margin: 10pt)\n" + body


def dump(directory, name, code):
    if directory:
        os.makedirs(directory, exist_ok=True)
        with open(os.path.join(directory, name), "w", encoding="utf-8") as f:
            f.write(code)


def run_default(engine, trials, dump_dir):
    print(f"=== RUNNING EXTENDED ADVERSARIAL FUZZING ({trials} RANDOM SEEDS) ===")
    passed = 0
    failed = 0
    for seed in range(1, trials + 1):
        key = f"fuzz-key-{seed}"
        # Both engines must get the same tree: the depth limit changes the tree, so it
        # is derived from the seed (depths 3-7, ten trees each) instead of drawn twice.
        max_depth = 3 + seed % 5
        code_cr = create_fuzz_document("current-release", key, seed, max_depth=max_depth)
        code_ldt = create_fuzz_document(engine, key, seed, max_depth=max_depth)

        sha_cr, err_cr = run_typst(code_cr)
        sha_ldt, err_ldt = run_typst(code_ldt)

        if sha_cr is None:
            print(f"Seed {seed:02d}: Baseline failed to compile! Error: {err_cr}")
            failed += 1
            dump(dump_dir, f"seed{seed:02d}_current-release.typ", code_cr)
            continue
        if sha_ldt is None:
            print(f"Seed {seed:02d}: {engine} failed to compile! Error: {err_ldt}")
            failed += 1
            dump(dump_dir, f"seed{seed:02d}_{engine}.typ", code_ldt)
            continue

        if sha_cr == sha_ldt:
            passed += 1
            print(f"Seed {seed:02d}: PASS (SHA256: {sha_cr[:12]}... matched)")
        else:
            print(f"Seed {seed:02d}: MISMATCH! CR={sha_cr[:12]} vs {engine}={sha_ldt[:12]}")
            failed += 1
            dump(dump_dir, f"seed{seed:02d}_current-release.typ", code_cr)
            dump(dump_dir, f"seed{seed:02d}_{engine}.typ", code_ldt)

    print(f"\nFUZZING RESULT: {passed}/{trials} PASSED, {failed} FAILED")
    return failed


def run_nested(engine, trials, dump_dir):
    print(f"=== RUNNING NESTED ADVERSARIAL FUZZING ({trials} RANDOM SEEDS) ===")
    passed = 0
    failed = 0
    suite = 0
    for seed in range(1, trials + 1):
        key = f"fuzz-nested-{seed}"
        spec = nested_spec(seed)
        tags = f'mp={spec["max_passes"]}{" dbg" if spec["debug"] else ""}'
        if spec["observers"]:
            tags += f' obs={len(spec["observers"])}'
        code_cr = create_nested_document("current-release", key, spec)
        code_eng = create_nested_document(engine, key, spec)
        sha_cr, err_cr = run_typst(code_cr)
        ref, ref_name, ref_code = sha_cr, "CR", code_cr
        if spec["observers"]:
            code_emu = create_nested_document("current-release", key, spec, emulate=True)
            sha_emu, err_emu = run_typst(code_emu)
            if sha_emu is None:
                print(f"Seed {seed:02d} [{tags}]: SUITE: the emulation fails to compile! Error: {err_emu}")
                failed += 1
                suite += 1
                dump(dump_dir, f"nested{seed:02d}_current-release-emulation.typ", code_emu)
                continue
            if sha_cr is None:
                ref, ref_name, ref_code = sha_emu, "CR emulation", code_emu
            elif sha_cr != sha_emu:
                print(f"Seed {seed:02d} [{tags}]: SUITE: current-release compiles, but its emulation renders "
                      f"a different PDF ({sha_cr[:12]} vs {sha_emu[:12]})")
                suite += 1
                dump(dump_dir, f"nested{seed:02d}_current-release.typ", code_cr)
                dump(dump_dir, f"nested{seed:02d}_current-release-emulation.typ", code_emu)
        if ref is None:
            print(f"Seed {seed:02d} [{tags}]: Baseline failed to compile! Error: {err_cr}")
            failed += 1
            dump(dump_dir, f"nested{seed:02d}_current-release.typ", code_cr)
            continue
        sha_eng, err_eng = run_typst(code_eng)
        if sha_eng is None:
            print(f"Seed {seed:02d} [{tags}]: {engine} failed to compile! Error: {err_eng}")
            failed += 1
            dump(dump_dir, f"nested{seed:02d}_{engine}.typ", code_eng)
            continue
        if sha_eng == ref:
            passed += 1
            print(f"Seed {seed:02d} [{tags}]: PASS (SHA256: {ref[:12]}... matched {ref_name})")
        else:
            print(f"Seed {seed:02d} [{tags}]: MISMATCH! {ref_name}={ref[:12]} vs {engine}={sha_eng[:12]}")
            failed += 1
            dump(dump_dir, f"nested{seed:02d}_reference.typ", ref_code)
            dump(dump_dir, f"nested{seed:02d}_{engine}.typ", code_eng)

    print(f"\nFUZZING RESULT (nested): {passed}/{trials} PASSED, {failed} FAILED"
          + (f", {suite} SUITE problems" if suite else ""))
    return failed + suite


def main():
    ap = argparse.ArgumentParser(description="PDF parity of random document trees against current-release.")
    # Engine compared with current-release (default: the active engine escalating).
    ap.add_argument("engine", nargs="?", default="escalating",
                    help="engine compared with current-release (default escalating; the earlier prototypes work too)")
    ap.add_argument("--nested", action="store_true",
                    help="random trees with nested motifs, observers and random max-passes/debug (see the header)")
    ap.add_argument("--seeds", type=int, default=50, help="run the seeds 1..N (default 50)")
    ap.add_argument("--dump", metavar="DIR", help="write the documents of failing seeds to DIR")
    args = ap.parse_args()
    if args.nested:
        bad = run_nested(args.engine, args.seeds, args.dump)
    else:
        bad = run_default(args.engine, args.seeds, args.dump)
    if bad > 0:
        sys.exit(1)


if __name__ == "__main__":
    main()
