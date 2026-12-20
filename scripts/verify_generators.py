#!/usr/bin/env python3
# ==============================================================================
#  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
#  Tag     : [testsuite]
#  Section : Abschnitt 6.4, Anhang D.1/D.2
#  KI      : Primär mit KI-Unterstützung unter menschlicher Aufsicht erstellt.
# ==============================================================================
"""Prüft die Generator-Sweeps 06S und 07S (22 Konfigurationen: PDF-Parität, Sollwerte, Obergrenzen).

Usage: python3 scripts/verify_generators.py [--quick] [--engines ...] [--generators 06 07]
"""

from __future__ import annotations

import argparse
import concurrent.futures as cf
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import threading
import time
from dataclasses import dataclass, field
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
ENGINES_DIR = ROOT / "engines"
VERIFY_DIR = ROOT / "results" / "verify"
REF_ENGINE = "current-release"
TIMESTAMP = "1700000000"

GENERATORS = {
    "06": "tests/06_generator/generator.typ",
    "07": "tests/07_realistic_generator/realistic_generator.typ",
}

# Keys of `expected` that are informational and not compared with `actual`.
IGNORED_KEYS = {"elements", "meta"}

# Configs that differ only in fixpoint-steps (K-independence check).
K_GROUP = ("k0", "k1", "k3", "k8")

EVAL_EXPR = (
    "(actual: query(<bench-actual>).map(m => m.value), "
    "expected: query(<bench-expected>).map(m => m.value), "
    "nonconverged: query(<bench-nonconverged>).map(m => m.value), "
    "debug-rects: query(<bench-debug-rect>).map(m => m.value))"
)


@dataclass(frozen=True)
class Config:
    name: str
    inputs: dict
    quick: bool = False
    passes: bool = False  # run the pass-count check


_SMALL = {"num-elements": 300}
CONFIGS = [
    Config("default", {}, quick=True),
    Config("small", {"num-elements": 300, "max-depth": 3}, passes=True),
    Config("tiny", {"num-elements": 40, "max-depth": 2}),
    Config("k0", {**_SMALL, "fixpoint-steps": 0}, quick=True, passes=True),
    Config("k1", {**_SMALL, "fixpoint-steps": 1}, passes=True),
    Config("k3", {**_SMALL, "fixpoint-steps": 3}, quick=True, passes=True),
    Config("k8", {**_SMALL, "fixpoint-steps": 8}, passes=True),
    Config("dens-0.1", {**_SMALL, "motif-density": 0.1}),
    Config("dens-0.9", {**_SMALL, "motif-density": 0.9}),
    Config("measure-0", {**_SMALL, "measure-ratio": 0}),
    Config("measure-1", {**_SMALL, "measure-ratio": 1}),
    Config("draw-0", {**_SMALL, "draw-ratio": 0}),
    Config("draw-1", {**_SMALL, "draw-ratio": 1}),
    Config("roles-neither", {**_SMALL, "measure-ratio": 0, "draw-ratio": 0}),
    Config("roles-classic", {**_SMALL, "measure-ratio": 1, "draw-ratio": 1}),
    Config("cx0", {**_SMALL, "motif-complexity": 0}),
    Config("cx2", {**_SMALL, "motif-complexity": 2}),
    Config("wrap0", {**_SMALL, "wrapper-chain-max": 0}),
    Config("wrap4", {**_SMALL, "wrapper-chain-max": 4}),
    Config("deep", {"num-elements": 600, "max-depth": 10}),
    Config("seed7", {**_SMALL, "seed": 7}),
    Config(
        "mixed",
        {**_SMALL, "motif-density": 0.9, "motif-complexity": 2, "wrapper-chain-max": 4,
         "measure-ratio": 0.5, "draw-ratio": 0.5, "fixpoint-steps": 1},
        quick=True,
        passes=True,
    ),
]


@dataclass
class Job:
    gen: str
    gen_path: str
    engine: str
    config: str
    inputs: dict
    kind: str = "main"  # main | neg | tight | conv | mp1 | mp2 | dbg-tight | dbg-conv (see pass_kinds)
    max_passes: int | None = None

    @property
    def debug(self) -> bool:
        """The run passes `debug: true` to weave (debug runs of the pass-count check)."""
        return self.kind.startswith("dbg")

    @property
    def stem(self) -> str:
        if self.kind == "main":
            return self.config
        return f"{self.config}@mp{self.max_passes}" + ("-dbg" if self.debug else "")

    @property
    def dir(self) -> Path:
        return VERIFY_DIR / self.gen / self.engine


@dataclass
class Result:
    job: Job
    ok: bool = False
    error: str = ""
    pdf_hash: str | None = None
    pages: int | None = None
    actual: list = field(default_factory=list)
    expected: list = field(default_factory=list)
    nonconverged: list = field(default_factory=list)
    debug_rects: list = field(default_factory=list)
    seconds: float = 0.0
    warnings: list = field(default_factory=list)
    files: list = field(default_factory=list)


# ----------------------------------------------------------------------------
# Running typst
# ----------------------------------------------------------------------------

def find_typst(explicit: str | None) -> str:
    if explicit:
        return explicit
    found = shutil.which("typst")
    if found:
        return found
    fallback = Path.home() / ".local" / "bin" / "typst"
    if fallback.exists():
        return str(fallback)
    sys.exit("error: typst not found (add it to PATH or pass --typst)")


def input_args(inputs: dict) -> list[str]:
    args = []
    for k, v in inputs.items():
        args += ["--input", f"{k}={v}"]
    return args


# Debug runs: the debug rect of the loop (the only red rect of a bench
# document) becomes a <bench-debug-rect> record holding its text.
DEBUG_RECT_RULE = (
    '#let _plain(c) = if type(c) == str { c } else if c.has("text") { c.text } '
    'else if c.has("children") { c.children.map(_plain).join() } else if c.has("body") { _plain(c.body) } '
    'else if c.func() == [ ].func() { " " } else { "" }\n'
    '#show rect: it => if it.fill == red { [#metadata(_plain(it.body)) <bench-debug-rect>#it] } else { it }\n'
)


def write_runner(job: Job, cmdline: str) -> Path:
    job.dir.mkdir(parents=True, exist_ok=True)
    runner = job.dir / f"{job.stem}.typ"
    # Line 4 must stay `tracked-weave` (parse_timings.py convention).
    runner.write_text(
        f"// verify runner (generated by scripts/verify_generators.py): "
        f"generator {job.gen}, engine {job.engine}, config {job.stem}\n"
        f'#import "/{engine_dir(job.engine)}/{job.engine}/setup.typ" as _engine\n'
        f'#import "/{job.gen_path}": render-bench\n'
        f"#let tracked-weave(fn, ..args) = fn(..args)\n"
        f"#let loom = (_engine.construct-loom)(<bench-suite>)\n"
        + (DEBUG_RECT_RULE + "#render-bench(loom, (..args) => tracked-weave(loom.weave, ..args, debug: true), "
           "inputs: sys.inputs)\n" if job.debug else
           "#render-bench(loom, (..args) => tracked-weave(loom.weave, ..args), inputs: sys.inputs)\n")
        + f"// {cmdline}\n",
        encoding="utf-8",
    )
    return runner


def short_error(text: str, lines: int = 12) -> str:
    # Drop package-download progress noise, keep the diagnostic itself.
    kept = [l for l in text.strip().splitlines()
            if not l.startswith("downloading ") and "ETA:" not in l]
    while kept and not kept[0].strip():
        kept.pop(0)
    out = kept[:lines]
    return "\n".join(out) if out else "(no output)"


def count_pages(pdf: bytes) -> int:
    return len(re.findall(rb"/Type\s*/Page(?![A-Za-z])", pdf))


def run_job(job: Job, typst: str, typst_jobs: int, timeout: float) -> Result:
    res = Result(job=job)
    inputs = dict(job.inputs)
    if job.max_passes is not None:
        inputs["force-max-passes"] = job.max_passes
    iargs = input_args(inputs)
    runner_rel = (job.dir / f"{job.stem}.typ").relative_to(ROOT)
    pdf = job.dir / f"{job.stem}.pdf"
    compile_cmd = [typst, "compile", "--root", str(ROOT), "--ignore-system-fonts",
                   "--creation-timestamp", TIMESTAMP, "--jobs", str(typst_jobs), *iargs,
                   str(runner_rel), str(pdf.relative_to(ROOT))]
    runner = write_runner(job, " ".join(["typst", *compile_cmd[1:]]))
    res.files.append(runner)
    started = time.monotonic()
    try:
        if job.kind == "main":
            cp = subprocess.run(compile_cmd, cwd=ROOT, capture_output=True, text=True, timeout=timeout)
            res.warnings += [l for l in cp.stderr.splitlines() if l.startswith("warning:")]
            if cp.returncode != 0 or not pdf.exists():
                res.error = "compile failed:\n" + short_error(cp.stderr)
                res.seconds = time.monotonic() - started
                return res
            data = pdf.read_bytes()
            res.pdf_hash = hashlib.sha256(data).hexdigest()
            res.pages = count_pages(data)
            res.files.append(pdf)
        res.seconds = time.monotonic() - started
        eval_cmd = [typst, "eval", "--root", str(ROOT), "--ignore-system-fonts",
                    "--creation-timestamp", TIMESTAMP, "--jobs", str(typst_jobs), *iargs,
                    "--in", str(runner_rel), EVAL_EXPR]
        ep = subprocess.run(eval_cmd, cwd=ROOT, capture_output=True, text=True, timeout=timeout)
        if job.kind != "main":
            res.seconds = time.monotonic() - started
            res.warnings += [l for l in ep.stderr.splitlines() if l.startswith("warning:")]
        # `typst eval` may exit 0 on errors, so the JSON output decides.
        try:
            values = json.loads(ep.stdout)
        except json.JSONDecodeError:
            res.error = "eval failed:\n" + short_error(ep.stderr or ep.stdout)
            return res
        if not isinstance(values, dict):
            res.error = f"eval returned unexpected value: {ep.stdout[:200]}"
            return res
        res.actual = values.get("actual") or []
        res.expected = values.get("expected") or []
        res.nonconverged = values.get("nonconverged") or []
        res.debug_rects = values.get("debug-rects") or []
        res.ok = True
    except subprocess.TimeoutExpired:
        res.error = f"timeout after {timeout:.0f} s"
        res.seconds = time.monotonic() - started
    except OSError as err:
        res.error = f"cannot run typst: {err}"
    return res


# ----------------------------------------------------------------------------
# Comparison helpers
# ----------------------------------------------------------------------------

def strip_ignored(v):
    if isinstance(v, dict):
        return {k: x for k, x in v.items() if k not in IGNORED_KEYS}
    return v


def diff(a, e, path="", out=None, limit=6):
    """Human-readable differences between actual `a` and expected `e`."""
    if out is None:
        out = []
    if len(out) >= limit:
        return out
    if isinstance(a, dict) and isinstance(e, dict):
        for k in sorted(set(a) | set(e), key=str):
            p = f"{path}.{k}" if path else str(k)
            if k not in a:
                out.append(f"{p}: missing in actual (expected {short(e[k])})")
            elif k not in e:
                out.append(f"{p}: unexpected in actual ({short(a[k])})")
            else:
                diff(a[k], e[k], p, out, limit)
            if len(out) >= limit:
                break
    elif isinstance(a, list) and isinstance(e, list):
        if len(a) != len(e):
            out.append(f"{path or '<root>'}: length {len(a)} != expected {len(e)}")
        for i, (x, y) in enumerate(zip(a, e)):
            diff(x, y, f"{path}[{i}]", out, limit)
            if len(out) >= limit:
                break
    elif a != e:
        out.append(f"{path or '<root>'}: actual {short(a)} != expected {short(e)}")
    return out


def short(v, n=80) -> str:
    s = json.dumps(v, ensure_ascii=False)
    return s if len(s) <= n else s[: n - 3] + "..."


def k_invariant(exp) -> dict:
    """The parts of `expected` that must not depend on K: chain[0] and meta
    without `figures` (06 counts its K figure motifs in meta.motifs)."""
    meta = dict(exp.get("meta") or {}) if isinstance(exp, dict) else {}
    figs = meta.pop("figures", None)
    if isinstance(figs, int) and isinstance(meta.get("motifs"), int):
        meta["motifs"] -= figs
    chain = exp.get("chain") if isinstance(exp, dict) else None
    return {"chain[0]": chain[0] if isinstance(chain, list) and chain else None, "meta": meta}


def is_zeroish(x) -> bool:
    if x in (0, None):
        return True
    if isinstance(x, dict):
        nums = [v for v in x.values() if isinstance(v, (int, float))]
        return bool(nums) and all(v == 0 for v in nums)
    return False


def pass_kinds(k: int) -> list[tuple[str, int]]:
    """The forced-max-passes runs of the pass-count check for a chain of K
    steps: (kind, max-passes). max-passes 1 and 2 only check the markers and
    are left out where K+1 or K+2 already runs them; the debug runs (debug:
    true) at K+2 and K+3 also only check the markers."""
    kinds = [("neg", k + 1), ("tight", k + 2), ("conv", k + 3)]
    forced = {mp for _, mp in kinds}
    return (kinds + [(f"mp{mp}", mp) for mp in (1, 2) if mp not in forced]
            + [("dbg-tight", k + 2), ("dbg-conv", k + 3)])


# ----------------------------------------------------------------------------
# Main
# ----------------------------------------------------------------------------

def parse_kv(items: list[str], what: str) -> dict:
    out = {}
    for item in items:
        if "=" not in item:
            raise SystemExit(f"error: {what} expects KEY=VALUE, got {item!r}")
        k, v = item.split("=", 1)
        out[k.strip()] = v.strip()
    return out


def split_list(values: list[str] | None) -> list[str]:
    out = []
    for v in values or []:
        out += [x for x in re.split(r"[,\s]+", v) if x]
    return out


def engine_dir(engine: str) -> str:
    return "engines"


def discover_engines() -> list[str]:
    names = sorted(p.name for p in ENGINES_DIR.iterdir() if (p / "setup.typ").exists())
    if REF_ENGINE in names:
        names.remove(REF_ENGINE)
        names.insert(0, REF_ENGINE)
    return names


def build_parser() -> argparse.ArgumentParser:
    ap = argparse.ArgumentParser(
        description="Verify the procedural benchmark generators across engines "
                    "(compile, PDF parity vs current-release, actual == expected, pass count).",
        formatter_class=argparse.RawDescriptionHelpFormatter,
        epilog="Flags: C compile/eval failed, H PDF hash != current-release, V actual != expected, "
               "N nonconvergence marker, P pass-count check failed, M loop markers (nonconvergence marker, "
               "debug rect) of the pass-count runs != current-release, w typst warnings (not fatal); "
               "K K-independence of k0/k1/k3/k8 failed (per generator).",
    )
    ap.add_argument("--engines", nargs="+", metavar="E",
                    help="engines to verify (space/comma separated; default: all in code/engines, "
                         "current-release is always included as reference)")
    ap.add_argument("--generators", nargs="+", metavar="G", default=None,
                    help="generator ids (default: 06 07)")
    ap.add_argument("--quick", action="store_true",
                    help="only the configs default, k0, k3, mixed")
    ap.add_argument("--configs", nargs="+", metavar="NAME",
                    help="run only these named configs (see --list-configs)")
    ap.add_argument("--config", action="append", default=[], metavar="KEY=VALUE",
                    help="input override applied on top of every selected config (repeatable)")
    ap.add_argument("--jobs", type=int, default=min(4, os.cpu_count() or 1),
                    help="parallel typst processes (default: min(4, cpu))")
    ap.add_argument("--keep", action="store_true",
                    help="also keep runner files and PDFs of successful runs "
                         "(files of failed runs are always kept)")
    ap.add_argument("--no-pass-check", action="store_true", help="skip the pass-count check")
    ap.add_argument("--timeout", type=float, default=1200, help="timeout per typst call in seconds")
    ap.add_argument("--list-configs", action="store_true", help="print the configurations and exit")
    ap.add_argument("--report", metavar="FILE", help="write all results as JSON to FILE")
    ap.add_argument("--verbose", action="store_true", help="print every finished run")
    ap.add_argument("--max-problems", type=int, default=40,
                    help="print at most this many problem lines (default 40; all go to --report)")
    ap.add_argument("--typst", help="typst binary (default: typst on PATH or ~/.local/bin/typst)")
    # Hidden: override/add a generator path, e.g. --generator-path xx=code/results/tmp/gen.typ
    ap.add_argument("--generator-path", action="append", default=[], help=argparse.SUPPRESS)
    return ap


def main() -> int:
    args = build_parser().parse_args()

    if args.list_configs:
        print(f"{'config':<14} {'quick':<6} {'pass':<5} inputs (on top of the generator defaults)")
        for c in CONFIGS:
            ins = " ".join(f"{k}={v}" for k, v in c.inputs.items()) or "(generator defaults)"
            print(f"{c.name:<14} {'yes' if c.quick else '':<6} {'yes' if c.passes else '':<5} {ins}")
        return 0

    registry = dict(GENERATORS)
    registry.update(parse_kv(args.generator_path, "--generator-path"))
    gens = split_list(args.generators) or ["06", "07"]
    unknown = [g for g in gens if g not in registry]
    if unknown:
        print(f"error: unknown generator id(s) {unknown}; known: {sorted(registry)}", file=sys.stderr)
        return 2

    all_engines = discover_engines()
    engines = split_list(args.engines) or list(all_engines)
    missing = [e for e in engines if e not in all_engines and not (ARCHIVE_DIR / e / "setup.typ").exists()]
    if missing:
        print(f"error: unknown engine(s) {missing}; available: {all_engines}", file=sys.stderr)
        return 2
    if REF_ENGINE not in engines:
        engines.insert(0, REF_ENGINE)
        print(f"note: added reference engine {REF_ENGINE}", file=sys.stderr)
    engines = [REF_ENGINE] + [e for e in dict.fromkeys(engines) if e != REF_ENGINE]

    by_name = {c.name: c for c in CONFIGS}
    if args.configs:
        names = split_list(args.configs)
        bad = [n for n in names if n not in by_name]
        if bad:
            print(f"error: unknown config(s) {bad}; see --list-configs", file=sys.stderr)
            return 2
        configs = [by_name[n] for n in names]
    elif args.quick:
        configs = [c for c in CONFIGS if c.quick]
    else:
        configs = list(CONFIGS)
    overrides = parse_kv(args.config, "--config")
    if "force-max-passes" in overrides:
        print("error: force-max-passes is set by the pass-count check, not via --config", file=sys.stderr)
        return 2

    typst = find_typst(args.typst)
    jobs = max(1, args.jobs)
    typst_jobs = max(1, (os.cpu_count() or 1) // jobs)
    do_passes = not args.no_pass_check

    problems: list[str] = []
    gen_paths = {}
    for g in gens:
        p = registry[g].lstrip("/")
        if not (ROOT / p).is_file():
            problems.append(f"{g}: generator file not found: {p}")
        else:
            gen_paths[g] = p

    main_jobs = []
    for g, gp in gen_paths.items():
        for c in configs:
            inputs = {**c.inputs, **overrides}
            for e in engines:
                main_jobs.append(Job(g, gp, e, c.name, inputs))
    # Largest documents first (the defaults), then by engine order.
    def size(j: Job) -> float:
        try:
            return float(j.inputs.get("num-elements", 1e9))
        except ValueError:
            return 1e9
    main_jobs.sort(key=lambda j: (j.config != "default", -size(j)))

    print(f"verify_generators: generators {' '.join(gen_paths) or '-'} | engines {len(engines)} | "
          f"configs {len(configs)}{' (quick)' if args.quick and not args.configs else ''} | "
          f"jobs {jobs} x typst -j {typst_jobs}", flush=True)

    results: dict[tuple, Result] = {}
    pass_scheduled: set = set()
    pass_k: dict[tuple, int | None] = {}
    lock = threading.Lock()
    total = len(main_jobs)
    done = 0
    last_report = time.monotonic()
    t0 = time.monotonic()

    with cf.ThreadPoolExecutor(max_workers=jobs) as pool:
        pending = {pool.submit(run_job, j, typst, typst_jobs, args.timeout): j for j in main_jobs}
        while pending:
            finished, _ = cf.wait(pending, return_when=cf.FIRST_COMPLETED)
            for fut in finished:
                job = pending.pop(fut)
                res = fut.result()
                with lock:
                    results[(job.gen, job.config, job.engine, job.kind)] = res
                    done += 1
                if args.verbose or not res.ok:
                    status = "ok" if res.ok else "ERROR"
                    mp = f" max-passes={job.max_passes}" if job.max_passes else ""
                    print(f"  [{done}/{total}] {job.gen} {job.stem:<16} {job.engine:<30}{mp} "
                          f"{status} {res.seconds:.1f}s", file=sys.stderr, flush=True)
                elif time.monotonic() - last_report > 30:
                    last_report = time.monotonic()
                    print(f"  ... {done}/{total} runs done ({time.monotonic() - t0:.0f}s)",
                          file=sys.stderr, flush=True)
                # Schedule the pass-count runs once K is known for (gen, config).
                cfg = by_name[job.config]
                key = (job.gen, job.config)
                if (do_passes and cfg.passes and job.kind == "main" and key not in pass_scheduled
                        and res.ok and len(res.expected) == 1):
                    exp = res.expected[0]
                    chain = exp.get("chain") if isinstance(exp, dict) else None
                    pass_scheduled.add(key)
                    if isinstance(chain, list) and chain:
                        k = len(chain) - 1
                        pass_k[key] = k
                        for e in engines:
                            for kind, mp in pass_kinds(k):
                                pj = Job(job.gen, job.gen_path, e, job.config, job.inputs, kind, mp)
                                pending[pool.submit(run_job, pj, typst, typst_jobs, args.timeout)] = pj
                                total += 1
                    else:
                        pass_k[key] = None

    elapsed = time.monotonic() - t0

    # ------------------------------------------------------------------ evaluate
    failed_files: set = set()
    counts = {"C": 0, "H": 0, "V": 0, "N": 0, "P": 0, "M": 0, "K": 0}
    report = []
    for g in gen_paths:
        print()
        print(f"== Generator {g}: {gen_paths[g]}")
        legend = "  ".join(f"E{i + 1}={e}{' (ref)' if e == REF_ENGINE else ''}" for i, e in enumerate(engines))
        print(f"   {legend}")
        header = f"   {'config':<15} {'K':>2} {'elems':>6} {'pages':>5} |"
        for i in range(len(engines)):
            header += f" {'E' + str(i + 1):<9}"
        print(header)
        k_group_exp = {}  # config name -> expected (K-independence check)
        for c in configs:
            key = (g, c.name)
            seen_errors: dict[str, str] = {}  # first error line -> engine that reported it
            ref = results.get((g, c.name, REF_ENGINE, "main"))
            exp0 = ref.expected[0] if ref and ref.ok and len(ref.expected) == 1 else None
            if exp0 is None:
                for e in engines:
                    r = results.get((g, c.name, e, "main"))
                    if r and r.ok and len(r.expected) == 1:
                        exp0 = r.expected[0]
                        break
            if c.name in K_GROUP and isinstance(exp0, dict):
                k_group_exp[c.name] = exp0
            chain = exp0.get("chain") if isinstance(exp0, dict) else None
            k_txt = str(len(chain) - 1) if isinstance(chain, list) and chain else "-"
            elems = exp0.get("elements", "-") if isinstance(exp0, dict) else "-"
            pages = ref.pages if ref and ref.pages is not None else "-"
            check_passes = do_passes and c.passes
            row = f"   {c.name + ('*' if check_passes else ''):<15} {k_txt:>2} {str(elems):>6} {str(pages):>5} |"
            for e in engines:
                r = results.get((g, c.name, e, "main"))
                flags = []
                notes = []
                where = f"{g} {c.name} {e}"
                if r is None:
                    flags.append("C")
                    notes.append("not run")
                elif not r.ok:
                    flags.append("C")
                    sig = " ".join(r.error.splitlines()[:2])
                    if sig in seen_errors:
                        notes.append(f"{r.error.splitlines()[0]} (same error as {seen_errors[sig]})")
                    else:
                        seen_errors[sig] = e
                        notes.append(r.error)
                else:
                    if len(r.expected) != 1:
                        flags.append("V")
                        notes.append(f"<bench-expected> found {len(r.expected)} times (expected once)")
                    if len(r.actual) != 1:
                        flags.append("V")
                        notes.append(f"<bench-actual> found {len(r.actual)} times (expected once)")
                    if len(r.expected) == 1 and len(r.actual) == 1:
                        d = diff(strip_ignored(r.actual[0]), strip_ignored(r.expected[0]))
                        if d:
                            flags.append("V")
                            notes.append("actual != expected: " + "; ".join(d))
                    if r.nonconverged:
                        flags.append("N")
                        notes.append(f"nonconvergence marker in normal run: {short(r.nonconverged)}")
                    if e != REF_ENGINE and ref is not None and ref.ok and r.pdf_hash != ref.pdf_hash:
                        flags.append("H")
                        notes.append(f"PDF hash {r.pdf_hash[:12]} != {REF_ENGINE} {ref.pdf_hash[:12]}")
                    if r.warnings:
                        notes.append("typst warnings: " + "; ".join(sorted(set(r.warnings))[:3]))
                if check_passes:
                    pflags, pnotes = check_pass_runs(results, g, c.name, e, exp0, pass_k.get(key, "unset"))
                    flags += pflags
                    notes += pnotes
                flags = list(dict.fromkeys(flags))
                for f in flags:
                    counts[f] += 1
                if flags:
                    for n in notes:
                        problems.append(f"{where}: {n}")
                    for kind in ("main", "neg", "tight", "conv", "mp1", "mp2", "dbg-tight", "dbg-conv"):
                        rr = results.get((g, c.name, e, kind))
                        if rr:
                            failed_files.update(rr.files)
                elif notes and args.verbose:
                    for n in notes:
                        print(f"   note {where}: {n}")
                w = "w" if r is not None and r.warnings else ""
                secs = f"{r.seconds:.1f}s" if r is not None and r.ok else ""
                cell = ("".join(flags) or "ok") + w
                row += f" {cell + ' ' + secs:<9}"
                report.append({
                    "generator": g, "config": c.name, "engine": e, "flags": flags, "notes": notes,
                    "inputs": {**by_name[c.name].inputs, **overrides},
                    "seconds": round(r.seconds, 2) if r else None, "pdf_hash": r.pdf_hash if r else None,
                    "pages": r.pages if r else None, "expected": exp0,
                    "actual": (r.actual[0] if r and len(r.actual) == 1 else None),
                })
            print(row)
        if any(do_passes and c.passes for c in configs):
            print("   * pass-count check: max-passes K+1 must leave chain[K] stale, K+2 and K+3 must be exact")
            print("     markers: <bench-nonconverged> at max-passes K+1, K+2, K+3, 1, 2 and with debug at K+2, K+3,")
            print("     and the debug rect of the debug runs, as in current-release (M)")
        if len(k_group_exp) >= 2:
            names = list(k_group_exp)
            base = k_invariant(k_group_exp[names[0]])
            bad = []
            for n in names[1:]:
                d = diff(k_invariant(k_group_exp[n]), base)
                if d:
                    bad.append(n)
                    problems.append(f"{g} {n}: K-independence: expected differs from {names[0]} "
                                    f"(K must not change the rest of the document; actual = {n}, "
                                    f"expected = {names[0]}): " + "; ".join(d))
            if bad:
                counts["K"] += 1
            print(f"   K-independence ({'/'.join(names)}: chain[0], meta without figures): "
                  f"{'FAIL (' + ', '.join(bad) + ')' if bad else 'ok'}")

    # ------------------------------------------------------------------ cleanup
    if not args.keep:
        for r in results.values():
            for f in r.files:
                if f not in failed_files:
                    try:
                        f.unlink()
                    except FileNotFoundError:
                        pass
        for g in gen_paths:
            for e in engines:
                d = VERIFY_DIR / g / e
                try:
                    d.rmdir()
                except OSError:
                    pass
            try:
                (VERIFY_DIR / g).rmdir()
            except OSError:
                pass

    if args.report:
        Path(args.report).write_text(json.dumps(report, indent=1, ensure_ascii=False), encoding="utf-8")

    print()
    n_runs = len(results)
    if problems:
        print("Problems:")
        if len(problems) > args.max_problems:
            hidden = len(problems) - args.max_problems
            problems = problems[: args.max_problems] + [f"... {hidden} more (see --report FILE)"]
        for p in problems:
            first, *rest = p.splitlines()
            print(f"   {first}")
            for line in rest:
                print(f"      {line}")
        if failed_files:
            print(f"   (files of failed runs kept under {VERIFY_DIR.relative_to(ROOT)}/)")
        summary = ", ".join(f"{k}={v}" for k, v in counts.items() if v)
        print(f"RESULT: FAIL ({summary or 'setup problems'}) - {n_runs} typst runs in {elapsed:.0f}s")
        return 1
    print(f"RESULT: OK - {n_runs} typst runs in {elapsed:.0f}s")
    return 0


def check_pass_runs(results, g, config, engine, exp0, k):
    """Checks the forced-max-passes runs of one engine (pass_kinds): the values
    of the runs K+1, K+2, K+3 (flag P) and the nonconvergence markers of all
    of them against current-release (flag M); returns (flags, notes)."""
    if k == "unset":
        return ["P"], ["pass-count check not run (no successful main run with <bench-expected>)"]
    if k is None:
        return ["P"], ["pass-count check impossible: expected has no non-empty `chain` array"]
    flags, notes = [], []
    exp_chain = exp0["chain"]
    # Every chain step is a percentage of the running total, so a zero base
    # (chain[0], e.g. a tiny document without counted positions) makes the
    # whole chain zero: the payload converges after two passes and neither the
    # negative check nor the nonconvergence marker can work.
    degenerate = exp_chain[0] in (0, None)
    runs = {kind: results.get((g, config, engine, kind)) for kind in ("neg", "tight", "conv")}
    for kind, mp in (("neg", k + 1), ("tight", k + 2), ("conv", k + 3)):
        r = runs[kind]
        label = f"max-passes={mp} ({kind})"
        if r is None or not r.ok:
            flags.append("P")
            notes.append(f"{label}: " + (r.error if r else "not run"))
            continue
        if len(r.actual) != 1:
            flags.append("P")
            notes.append(f"{label}: <bench-actual> found {len(r.actual)} times")
            continue
        act = r.actual[0]
        act_chain = act.get("chain") if isinstance(act, dict) else None
        if kind == "neg":
            if not isinstance(act_chain, list) or len(act_chain) != len(exp_chain):
                flags.append("P")
                notes.append(f"{label}: actual.chain has wrong shape: {short(act_chain)}")
            elif act_chain[:k] != exp_chain[:k]:
                flags.append("P")
                notes.append(f"{label}: steps 0..{k - 1} should already be correct: "
                             f"{short(act_chain)} vs {short(exp_chain)}")
            elif act_chain[k] == exp_chain[k]:
                if degenerate or is_zeroish(exp_chain[k]):
                    notes.append(f"{label}: degenerate (expected chain[{k}] is zero), negative check skipped")
                else:
                    flags.append("P")
                    notes.append(f"{label}: chain[{k}] is already correct with one pass too few "
                                 f"(the K-step dependency chain is not genuine)")
        else:
            d = diff(strip_ignored(act), strip_ignored(exp0))
            if d:
                flags.append("P")
                notes.append(f"{label}: actual != expected: " + "; ".join(d))
            if kind == "tight" and engine == REF_ENGINE and k >= 1 and degenerate:
                notes.append(f"{label}: degenerate (expected chain[0] is zero, converges after two passes), "
                             f"nonconvergence-marker check skipped")
            elif kind == "tight" and engine == REF_ENGINE and k >= 1 and not r.nonconverged:
                flags.append("P")
                notes.append(f"{label}: expected a <bench-nonconverged> marker (fixpoint not yet confirmed); "
                             f"does render-bench pass handle-nonconvergence (cm.emit-bench)?")
            if kind == "conv" and r.nonconverged:
                flags.append("P")
                notes.append(f"{label}: not converged after K+2 = {k + 2} measure passes: {short(r.nonconverged)}")

    # Loop markers: every engine calls handle-nonconvergence in the same runs
    # as current-release, with the same `iterations`, and with debug on emits
    # the same debug rect. Failed runs are reported above (K+1..K+3) or here
    # (1, 2, debug runs); a failed reference run is reported in the
    # reference's column.
    for kind, mp in pass_kinds(k):
        r = results.get((g, config, engine, kind))
        label = f"max-passes={mp} ({kind})"
        if r is None or not r.ok:
            if kind.startswith("mp") or kind.startswith("dbg"):
                flags.append("P")
                notes.append(f"{label}: " + (r.error if r else "not run"))
            continue
        if engine == REF_ENGINE:
            if mp <= 2 and r.nonconverged:
                flags.append("P")
                notes.append(f"{label}: <bench-nonconverged> marker with at most one measure pass: "
                             f"{short(r.nonconverged)}")
            # The loop converges within K+2 measure passes, so max-passes K+3
            # shows the debug rect (a check of the debug run itself).
            if kind == "dbg-conv" and len(r.debug_rects) != 1:
                flags.append("P")
                notes.append(f"{label}: expected one debug rect, found {short(r.debug_rects)}")
            continue
        ref = results.get((g, config, REF_ENGINE, kind))
        if ref is None or not ref.ok:
            continue
        if r.nonconverged != ref.nonconverged:
            flags.append("M")
            notes.append(f"{label}: <bench-nonconverged> {short(r.nonconverged)} != {REF_ENGINE} "
                         f"{short(ref.nonconverged)}")
        if r.debug_rects != ref.debug_rects:
            flags.append("M")
            notes.append(f"{label}: debug rects {short(r.debug_rects)} != {REF_ENGINE} {short(ref.debug_rects)}")
    return flags, notes


if __name__ == "__main__":
    sys.exit(main())
