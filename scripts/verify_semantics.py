#!/usr/bin/env python3
# ==============================================================================
#  Loom · Bachelorarbeit (Leonie Juna Ziechmann, BTU Cottbus-Senftenberg)
#  Tag     : [testsuite]
#  Section : Abschnitt 6.4, Anhang D.1/D.3
#  KI      : Primär mit KI-Unterstützung unter menschlicher Aufsicht erstellt.
# ==============================================================================
"""Prüft die 23 semantischen Testfälle in tests/semantic/ (Aufzeichnungen + PDF-Parität gegen current-release).

Usage: python3 scripts/verify_semantics.py [--engines ...] [--cases ...] [--list]
"""

from __future__ import annotations

import argparse
import concurrent.futures as cf
import hashlib
import itertools
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
from dataclasses import dataclass, field
from pathlib import Path
from typing import Callable

ROOT = Path(__file__).resolve().parents[1]
ENGINES_DIR = ROOT / "engines"
CASES_DIR = Path(__file__).resolve().parents[1] / "tests" / "semantic"
REF_ENGINE = "current-release"
# Oracle for the numbering of paths and relative ids and for static content.
ORACLE = "state-tree"
# Default engines: the final engine family.
FAMILY = ("remeasure", "state-tree", "escalating")
TIMESTAMP = "1700000000"
EVAL_EXPR = "query(<out>).map(it => it.value)"
# Store cases: reference engine, the second evaluation with statistics, and the
# records of the loop bookkeeping that are left out of the comparison.
STORE_ORACLE = "escalating"
STATS_EXPR = "(query(<out>).map(it => it.value), query(<loom-escalation-stats>).map(it => it.value))"
LOOP_RECORDS = ("nc", "rect")
STORE_DEVIATION = ("loop bookkeeping of v0.1.1: the family calls the nonconvergence handler and emits the debug "
                   f"rect like current-release, {STORE_ORACLE} calls the handler one round late and already at "
                   "max-passes 2 and emits no debug rect (records \"nc\" and \"rect\" differ)")
# Default install location of the dev container (as in verify_generators.py).
FALLBACK_TYPST = str(Path("~/.local/bin/typst").expanduser())


# ----------------------------------------------------------------------------
# Expected results of documented deviations
# ----------------------------------------------------------------------------

@dataclass(frozen=True)
class FromEngine:
    """Expected result: the result of another engine with the same inputs."""
    engine: str
    why: str


@dataclass(frozen=True)
class FromInputs:
    """Expected result: current-release with extra inputs (an emulation that
    the case document implements)."""
    inputs: tuple  # ((key, value), ...)
    why: str


@dataclass(frozen=True)
class FromRecords:
    """Expected result: current-release's records passed through `fn`
    (current-release's PDF hash and errors are kept)."""
    fn: Callable[[list], list]
    why: str


def sys_pass_convention(records: list) -> list:
    """inj.typ: the family calls the injector, scopes and measures with sys.pass
    "measure" and draw with "draw". Every field of a record except the record
    kind (first) and the pass seen by draw (last) becomes "measure"."""
    out = []
    for rec in records:
        if isinstance(rec, list) and len(rec) >= 2:
            out.append([rec[0]] + ["measure"] * (len(rec) - 2) + [rec[-1]])
        else:
            out.append(rec)
    return out


# ----------------------------------------------------------------------------
# Cases
# ----------------------------------------------------------------------------

@dataclass
class Case:
    name: str
    matrix: dict            # input key -> list of values; all combinations run
    render: bool = False    # also compare the PDF hash
    expect: object = None   # FromEngine | FromInputs | FromRecords | None
    # Input combinations in which current-release fails by design (checked:
    # a failure elsewhere, or success here, is reported as a suite problem).
    ref_fails: Callable[[dict], bool] = lambda inp: False
    # Store case: runs only on engines with local stores, reference
    # STORE_ORACLE (see the module docstring).
    stores: bool = False


def _mp(inp: dict) -> int:
    return int(inp.get("mp", "0"))


BOOL = ["false", "true"]

CASES = [
    Case("lazy", {"mp": ["1", "2", "3", "4", "5", "6"], "dbg": BOOL}, render=True),
    Case("lazy2", {"case": [str(i) for i in range(6)], "mp": ["1", "2", "3", "5"], "dbg": BOOL}, render=True),
    Case("nc", {"mp": ["0", "1", "2", "3", "4"], "limit": ["1", "2", "100"]}, render=True),
    Case("flag", {"mp": ["1", "2", "3", "4", "5"], "dbg": BOOL}, render=True),
    Case("dbg", {"mp": ["2", "3", "4", "5"], "cap": ["1", "2", "3"]}, render=True),
    Case("dbgscope", {"dbg": BOOL}, render=True),
    Case("obs", {"mp": ["1", "2", "3", "4"], "dbg": BOOL, "limit": ["1", "100"]},
         expect=FromInputs((("ref", "fix"),),
                           "observers with loop content: current-release fails ('cannot join content with "
                           "dictionary'); the family prepends the loop content to the director "
                           "(expected: current-release with ref=fix, which emulates this)"),
         ref_fails=lambda inp: _mp(inp) >= 3 and (inp["limit"] == "100" or inp["dbg"] == "true")),
    Case("obs2", {"mp": ["2", "3", "4"], "dbg": BOOL, "conv": BOOL},
         expect=FromInputs((("ref", "fix"),),
                           "observers with loop content (also the empty content of the default handler): "
                           "current-release fails; the family prepends it to the director "
                           "(expected: current-release with ref=fix)"),
         ref_fails=lambda inp: _mp(inp) >= 3 and (inp["conv"] == "false" or inp["dbg"] == "true")),
    Case("cont", {"case": [str(i) for i in range(18)]}, render=True),
    Case("heading", {}, render=True,
         expect=FromEngine(ORACLE, "labelled static heading: current-release fails ('unexpected argument: "
                                   f"label'); the family keeps static content like {ORACLE} "
                                   f"(expected: {ORACLE})"),
         ref_fails=lambda inp: True),
    Case("heading2", {}, render=True, ref_fails=lambda inp: True),
    Case("paths", {"doc": ["0", "1"]}, render=True,
         expect=FromEngine(ORACLE, f"paths and relative ids numbered like {ORACLE}, thesis section 5.3 "
                                   f"(expected: {ORACLE})")),
    Case("atype", {"arg": ["director", "observer", "none"]},
         ref_fails=lambda inp: inp["arg"] != "none"),
    Case("inj", {"mp": ["1", "2", "3", "4"]},
         expect=FromRecords(sys_pass_convention,
                            "sys.pass convention: injector, scopes and measures see 'measure', draw sees "
                            "'draw' (expected: current-release's records with the injector/scope/measure "
                            "fields set to 'measure')")),
    Case("demand", {"mp": ["1", "3"]}, render=True),
    Case("demand2", {"case": [str(i) for i in range(6)], "mp": ["1", "3"]}, render=True),
    Case("kinds", {"case": ["0", "1", "2", "3"], "mp": ["1", "2", "4"], "dbg": BOOL}, render=True),
    Case("nooutput", {"case": [str(i) for i in range(7)]}, render=True),
    # The payload of kx converges at pass 2 (loop content at mp 3, and at mp >= 4 with debug), that
    # of k3 at pass 3 (loop content at mp 3 and 4, and at mp >= 5 with debug).
    Case("kx", {"mp": ["1", "2", "3", "4", "5", "6"], "dbg": BOOL, "obs": BOOL}, render=True,
         expect=FromInputs((("ref", "fix"),),
                           "observers with loop content: current-release fails; the family prepends the "
                           "loop content to the director (expected: current-release with ref=fix)"),
         ref_fails=lambda inp: inp["obs"] == "true" and (_mp(inp) == 3 or (_mp(inp) >= 4 and inp["dbg"] == "true"))),
    Case("k3", {"mp": ["1", "2", "3", "4", "5", "6"], "dbg": BOOL, "obs": BOOL}, render=True,
         expect=FromInputs((("ref", "fix"),),
                           "observers with loop content: current-release fails; the family prepends the "
                           "loop content to the director (expected: current-release with ref=fix)"),
         ref_fails=lambda inp: inp["obs"] == "true" and (_mp(inp) in (3, 4) or (_mp(inp) >= 5 and inp["dbg"] == "true"))),
    # Local stores (engines with stores only; reference STORE_ORACLE).
    Case("stores", {"case": [str(i) for i in range(11)], "mp": ["1", "2", "3", "4", "8"], "dbg": BOOL}, stores=True),
    Case("stores-k3", {"case": [str(i) for i in range(6)], "mp": ["1", "2", "3", "4", "8"], "dbg": BOOL}, stores=True),
    Case("stores-partial", {"case": [str(i) for i in range(6)], "mp": ["1", "2", "3", "4", "8"], "dbg": BOOL},
         stores=True),
]
CASES_BY_NAME = {c.name: c for c in CASES}


def combinations(case: Case) -> list[tuple]:
    """All input combinations of a case as tuples of (key, value) pairs."""
    keys = list(case.matrix)
    return [tuple(zip(keys, values)) for values in itertools.product(*(case.matrix[k] for k in keys))]


def fmt_inputs(inputs: tuple) -> str:
    return " ".join(f"{k}={v}" for k, v in inputs) or "-"


# ----------------------------------------------------------------------------
# Running typst
# ----------------------------------------------------------------------------

@dataclass
class Result:
    records: list | None = None
    pdf: str | None = None      # SHA-256 of the PDF (render cases only)
    error: str | None = None    # first error line
    # Store cases: per-round [evaluated, scope, measure] of the run with
    # escalation-stats=true, and whether its records equal `records`.
    stats: list | None = None
    stats_records: bool | None = None


@dataclass
class Run:
    engine: str
    case: str
    inputs: tuple               # case inputs plus extra inputs, without `engine`
    render: bool
    tag: str = ""               # "self": second run of current-release
    stats: bool = False         # store case: also run with escalation-stats=true
    result: Result = field(default_factory=Result)
    seconds: float = 0.0

    @property
    def stem(self) -> str:
        s = "_".join(f"{k}-{v}" for k, v in self.inputs) or "default"
        return re.sub(r"[^A-Za-z0-9_.=-]", "_", s) + (f"_{self.tag}" if self.tag else "")


def find_typst(explicit: str | None) -> str | None:
    if explicit:
        return explicit
    found = shutil.which("typst")
    if found:
        return found
    if Path(FALLBACK_TYPST).exists():
        return FALLBACK_TYPST
    return None


def first_error(stderr: str, stdout: str = "") -> str:
    lines = [l.rstrip() for l in (stderr or "").splitlines()]
    for l in lines:
        if l.startswith("error:"):
            return l
    for l in lines + (stdout or "").splitlines():
        if l.strip() and not l.startswith("warning:"):
            return l.strip()
    return "error: (no output)"


def run_one(run: Run, typst: str, typst_jobs: int, timeout: float, outdir: Path) -> Run:
    case_file = (CASES_DIR / f"{run.case}.typ").relative_to(ROOT)
    iargs = ["--input", f"engine={run.engine}"]
    if engine_dir(run.engine) != ENGINES_DIR:
        iargs += ["--input", f"engine-dir={engine_dir(run.engine).name}"]
    for k, v in run.inputs:
        iargs += ["--input", f"{k}={v}"]
    common = ["--root", str(ROOT), "--ignore-system-fonts", "--jobs", str(typst_jobs)]
    base = outdir / run.engine / run.case
    base.mkdir(parents=True, exist_ok=True)
    started = time.monotonic()
    res = run.result
    try:
        ep = subprocess.run([typst, "eval", *common, *iargs, "--in", str(case_file), EVAL_EXPR],
                            cwd=ROOT, capture_output=True, text=True, timeout=timeout)
        records = None
        if ep.returncode == 0:
            try:
                records = json.loads(ep.stdout)
            except json.JSONDecodeError:
                records = None
        if records is None or not isinstance(records, list):
            res.error = first_error(ep.stderr, ep.stdout)
            (base / f"{run.stem}.err").write_text(ep.stderr + ep.stdout, encoding="utf-8")
        else:
            res.records = records
            (base / f"{run.stem}.json").write_text(json.dumps(records, indent=1), encoding="utf-8")
            if run.stats:
                sp = subprocess.run([typst, "eval", *common, *iargs, "--input", "escalation-stats=true",
                                     "--in", str(case_file), STATS_EXPR],
                                    cwd=ROOT, capture_output=True, text=True, timeout=timeout)
                try:
                    stats_records, stats = json.loads(sp.stdout) if sp.returncode == 0 else (None, None)
                except (json.JSONDecodeError, ValueError):
                    stats_records, stats = None, None
                if not isinstance(stats, list) or not stats or not isinstance(stats[0], list):
                    res.records = None
                    res.error = "error: statistics run: " + (first_error(sp.stderr, sp.stdout)
                                                             if sp.returncode != 0 else "no <loom-escalation-stats>")
                    (base / f"{run.stem}.err").write_text(sp.stderr + sp.stdout, encoding="utf-8")
                else:
                    res.stats = [[r.get("evaluated"), r.get("scope"), r.get("measure")] for r in stats[0]]
                    res.stats_records = stats_records == records
            if run.render:
                pdf = base / f"{run.stem}.pdf"
                cp = subprocess.run([typst, "compile", *common, "--creation-timestamp", TIMESTAMP, *iargs,
                                     str(case_file), str(pdf)],
                                    cwd=ROOT, capture_output=True, text=True, timeout=timeout)
                if cp.returncode != 0 or not pdf.exists():
                    res.records = None
                    res.error = first_error(cp.stderr, cp.stdout)
                    (base / f"{run.stem}.err").write_text(cp.stderr + cp.stdout, encoding="utf-8")
                else:
                    res.pdf = hashlib.sha256(pdf.read_bytes()).hexdigest()
    except subprocess.TimeoutExpired:
        res.records = None
        res.error = f"error: timeout after {timeout:.0f} s"
    except OSError as err:
        res.records = None
        res.error = f"error: cannot run typst: {err}"
    run.seconds = time.monotonic() - started
    return run


# ----------------------------------------------------------------------------
# Comparison
# ----------------------------------------------------------------------------

def same(a: Result, b: Result) -> bool:
    if a.error is not None or b.error is not None:
        return a.error == b.error
    return a.records == b.records and a.pdf == b.pdf


def short(v, n: int = 110) -> str:
    s = json.dumps(v, ensure_ascii=False, separators=(",", ":"))
    return s if len(s) <= n else s[: n - 3] + "..."


def first_diff(got: list, exp: list) -> str | None:
    for i, (g, e) in enumerate(zip(got, exp)):
        if g != e:
            return f"record {i}: {short(g)} != expected {short(e)}"
    if len(got) > len(exp):
        return f"record {len(exp)}: extra {short(got[len(exp)])} ({len(got)} records, expected {len(exp)})"
    if len(got) < len(exp):
        return f"record {len(got)}: missing {short(exp[len(got)])} ({len(got)} records, expected {len(exp)})"
    return None


def judge(got: Result, ref: Result, exp: Result) -> tuple[str, str]:
    """Status and message of an engine result `got`, given current-release's
    result `ref` and the expected result `exp` (== ref without deviation)."""
    if same(got, exp):
        return ("ok" if same(exp, ref) else "DEV"), ""
    if got.error is not None:
        return "ERR", got.error + (f"  (expected: {exp.error})" if exp.error is not None else "")
    if exp.error is not None:
        return "DIFF", f"compiles ({len(got.records)} records), expected {exp.error}"
    d = first_diff(got.records, exp.records)
    if d is None:
        d = f"records equal, PDF differs (sha256 {str(got.pdf)[:12]} != expected {str(exp.pdf)[:12]})"
    return "DIFF", d


def strip_loop(records: list) -> list:
    """Records without the loop bookkeeping records (store cases)."""
    return [r for r in records if not (isinstance(r, list) and r and r[0] in LOOP_RECORDS)]


def judge_stores(got: Result, ref: Result) -> tuple[str, str]:
    """Status and message of a store run `got` against the STORE_ORACLE run
    `ref` (see the module docstring)."""
    if got.error is not None or ref.error is not None:
        if got.error == ref.error:
            return "ok", ""
        if got.error is not None:
            return "ERR", got.error + (f"  (reference: {ref.error})" if ref.error is not None else "")
        return "DIFF", f"compiles ({len(got.records)} records), reference {STORE_ORACLE} fails: {ref.error}"
    d = first_diff(strip_loop(got.records), strip_loop(ref.records))
    if d is not None:
        return "DIFF", d + " (records without the loop bookkeeping)"
    if got.stats != ref.stats:
        return "DIFF", (f"per-round [evaluated, scope, measure] {short(got.stats)} != {STORE_ORACLE} "
                        f"{short(ref.stats)}")
    if not got.stats_records:
        return "DIFF", "the records of the run with escalation-stats=true differ from those without"
    return ("ok" if got.records == ref.records else "DEV"), ""


def expected_result(case: Case, inputs: tuple, runs: dict) -> Result:
    """The reference of a row for engines other than current-release."""
    ref = runs[(REF_ENGINE, case.name, inputs, "")].result
    exp = case.expect
    if exp is None:
        return ref
    if isinstance(exp, FromEngine):
        run = runs.get((exp.engine, case.name, inputs, ""))
        if run is None:
            return Result(error=f"error: reference engine {exp.engine} not found")
        return run.result
    if isinstance(exp, FromInputs):
        return runs[(REF_ENGINE, case.name, inputs + exp.inputs, "")].result
    if isinstance(exp, FromRecords):
        if ref.error is not None:
            return ref
        return Result(records=exp.fn(ref.records), pdf=ref.pdf)
    raise TypeError(exp)


# ----------------------------------------------------------------------------
# Main
# ----------------------------------------------------------------------------

def split_list(values: list[str] | None) -> list[str]:
    out = []
    for v in values or []:
        out += [x for x in re.split(r"[,\s]+", v) if x]
    return out


def discover_engines() -> list[str]:
    """Available engines in code/engines/."""
    return sorted(p.name for p in ENGINES_DIR.iterdir() if (p / "setup.typ").exists())


def engine_dir(engine: str) -> Path:
    """The directory that holds the engine: code/engines/."""
    return ENGINES_DIR


def has_stores(engine: str) -> bool:
    """An engine with local stores exposes `store: (...)` in construct-loom
    (the check of escalation_report.py)."""
    setup = (engine_dir(engine) / engine / "setup.typ").read_text(encoding="utf-8")
    return re.search(r"^\s*store:\s*\(", setup, re.M) is not None


def build_parser() -> argparse.ArgumentParser:
    ap = argparse.ArgumentParser(
        description="Semantic parity of Loom benchmark engines with current-release "
                    "(cases in code/tests/semantic/).",
        formatter_class=argparse.RawDescriptionHelpFormatter,
        epilog="Cells: ok = same as current-release, DEV = documented deviation matched, "
               "DIFF = first differing record / PDF hash, ERR = first error line. "
               "Exit status 0 only if every selected engine is ok or DEV everywhere.",
    )
    ap.add_argument("--engines", nargs="+", metavar="E",
                    help="engines to check (space/comma separated; default: " + " ".join(FAMILY) + ")")
    ap.add_argument("--cases", nargs="+", metavar="C", help="cases to run (default: all, see --list)")
    ap.add_argument("--typst", help="typst binary (default: typst on PATH, else ~/.local/bin/typst)")
    ap.add_argument("--keep", action="store_true",
                    help="keep the output directory (records as JSON, PDFs, stderr of failed runs)")
    ap.add_argument("--jobs", type=int, default=2, help="parallel typst processes (default 2)")
    ap.add_argument("--engine-input", action="append", default=[], metavar="KEY=VALUE",
                    help="extra input for the runs of the selected engines only, e.g. escalation=off "
                         "(repeatable; current-release and the reference runs do not get it)")
    ap.add_argument("--timeout", type=float, default=300, help="timeout per typst call in seconds (default 300)")
    ap.add_argument("--verbose", action="store_true", help="print full records for every DIFF")
    ap.add_argument("--list", action="store_true", help="print the cases and their input matrices and exit")
    return ap


def main() -> int:
    args = build_parser().parse_args()

    if args.list:
        for c in CASES:
            n = len(combinations(c))
            matrix = " ".join(f"{k}={','.join(v)}" for k, v in c.matrix.items()) or "-"
            flags = ("render " if c.render else "") + ("deviation" if c.expect else "") + ("stores" if c.stores else "")
            print(f"{c.name:<12} {n:>3} input combinations  {matrix:<44} {flags}")
            if c.expect:
                print(f"{'':<12} deviation: {c.expect.why}")
        return 0

    available = discover_engines()
    if args.engines:
        engines = list(dict.fromkeys(split_list(args.engines)))
    else:
        missing = [e for e in FAMILY if e not in available]
        if missing:
            print(f"error: default engines missing in code/engines: {' '.join(missing)} "
                  f"(pass --engines E ...)", file=sys.stderr)
            return 2
        engines = list(FAMILY)
    unknown = [e for e in engines if e not in available]
    if unknown:
        print(f"error: unknown engine(s) {unknown}; available: {' '.join(available)}", file=sys.stderr)
        return 2
    if REF_ENGINE not in available:
        print(f"error: reference engine {REF_ENGINE} not found", file=sys.stderr)
        return 2

    if args.cases:
        names = list(dict.fromkeys(split_list(args.cases)))
        bad = [n for n in names if n not in CASES_BY_NAME]
        if bad:
            print(f"error: unknown case(s) {bad}; see --list", file=sys.stderr)
            return 2
        cases = [CASES_BY_NAME[n] for n in names]
    else:
        cases = list(CASES)
    for c in cases:
        if not (CASES_DIR / f"{c.name}.typ").is_file():
            print(f"error: case file missing: {(CASES_DIR / (c.name + '.typ')).relative_to(ROOT)}", file=sys.stderr)
            return 2

    extra = []
    for item in args.engine_input:
        if "=" not in item or item.startswith("engine="):
            print(f"error: --engine-input expects KEY=VALUE (not engine=...), got {item!r}", file=sys.stderr)
            return 2
        k, v = item.split("=", 1)
        extra.append((k.strip(), v.strip()))
    extra = tuple(extra)

    typst = find_typst(args.typst)
    if typst is None:
        print("error: typst not found (add it to PATH or pass --typst)", file=sys.stderr)
        return 2
    try:
        version = subprocess.run([typst, "--version"], capture_output=True, text=True).stdout.strip()
    except OSError as err:
        print(f"error: cannot run {typst}: {err}", file=sys.stderr)
        return 2
    jobs = max(1, args.jobs)
    typst_jobs = max(1, (os.cpu_count() or 1) // jobs)

    # Runs: current-release (reference), expectation sources, selected engines.
    runs: dict[tuple, Run] = {}

    def add(engine: str, case: Case, inputs: tuple, tag: str = "") -> None:
        key = (engine, case.name, inputs, tag)
        if key not in runs:
            runs[key] = Run(engine, case.name, inputs, case.render, tag, stats=case.stores)

    stores = {e: has_stores(e) for e in engines}
    rows = []
    oracle_missing = set()
    for c in cases:
        for inputs in combinations(c):
            rows.append((c, inputs))
            if c.stores:
                # Reference: STORE_ORACLE with the engine inputs; only engines with stores.
                if any(stores.values()):
                    if STORE_ORACLE in available:
                        add(STORE_ORACLE, c, inputs + extra, "oracle")
                    else:
                        oracle_missing.add(STORE_ORACLE)
                for e in engines:
                    if stores[e]:
                        add(e, c, inputs + extra)
                continue
            add(REF_ENGINE, c, inputs)
            if isinstance(c.expect, FromEngine):
                if c.expect.engine in available:
                    add(c.expect.engine, c, inputs)
                else:
                    oracle_missing.add(c.expect.engine)
            elif isinstance(c.expect, FromInputs):
                add(REF_ENGINE, c, inputs + c.expect.inputs)
            for e in engines:
                if e == REF_ENGINE:
                    add(e, c, inputs, "self")
                else:
                    add(e, c, inputs + extra)
    for o in sorted(oracle_missing):
        print(f"warning: reference engine {o} not found; its cases report ERR", file=sys.stderr)

    outdir = Path(tempfile.mkdtemp(prefix="semantic_parity_"))
    print(f"semantic_parity: {len(cases)} cases, {len(rows)} input combinations, {len(runs)} runs | "
          f"engines: {' '.join(engines)} | reference: {REF_ENGINE} | jobs {jobs} | {version}"
          + (f" | engine inputs: {fmt_inputs(extra)}" if extra else ""), flush=True)

    t0 = time.monotonic()
    done = 0
    last = t0
    with cf.ThreadPoolExecutor(max_workers=jobs) as pool:
        futures = [pool.submit(run_one, r, typst, typst_jobs, args.timeout, outdir) for r in runs.values()]
        for fut in cf.as_completed(futures):
            fut.result()
            done += 1
            if time.monotonic() - last > 15:
                last = time.monotonic()
                print(f"  ... {done}/{len(runs)} runs ({last - t0:.0f}s)", file=sys.stderr, flush=True)
    elapsed = time.monotonic() - t0

    # ------------------------------------------------------------------ table
    counts = {e: {"ok": 0, "DEV": 0, "DIFF": 0, "ERR": 0} for e in engines}
    problems = []
    suite = []
    dev_cases = {}
    wc = max(len("case"), *(len(c.name) for c, _ in rows))
    wi = max(len("inputs"), *(len(fmt_inputs(i)) for _, i in rows))
    widths = [max(4, len(e)) for e in engines]
    header = f"{'case':<{wc}}  {'inputs':<{wi}}  {'cr':<5}" + "".join(f"  {e:<{w}}" for e, w in zip(engines, widths))
    print()
    print(header)
    print("-" * len(header))
    for c, inputs in rows:
        where = f"{c.name} {fmt_inputs(inputs)}"
        if c.stores:
            oracle = runs.get((STORE_ORACLE, c.name, inputs + extra, "oracle"))
            if oracle is not None and oracle.result.error is not None:
                suite.append(f"{where}: the reference {STORE_ORACLE} fails: {oracle.result.error}")
            cells = []
            for e in engines:
                run = runs.get((e, c.name, inputs + extra, ""))
                if run is None or oracle is None:
                    cells.append("-")
                    continue
                status, msg = judge_stores(run.result, oracle.result)
                counts[e][status] += 1
                cells.append(status)
                if status in ("DIFF", "ERR"):
                    problems.append((where, e, status, msg, run.result, oracle.result))
                elif status == "DEV":
                    dev_cases[c.name] = STORE_DEVIATION
            print(f"{c.name:<{wc}}  {fmt_inputs(inputs):<{wi}}  {'-':<5}"
                  + "".join(f"  {s:<{w}}" for s, w in zip(cells, widths)))
            continue
        ref = runs[(REF_ENGINE, c.name, inputs, "")].result
        exp = expected_result(c, inputs, runs)
        # Suite checks: current-release fails exactly where the case declares it,
        # a documented deviation has a result, and an emulation reproduces
        # current-release wherever current-release compiles.
        declared = c.ref_fails(dict(inputs))
        if ref.error is not None:
            cr = "fails" if declared else "ERR!"
            if not declared:
                suite.append(f"{where}: {REF_ENGINE} fails: {ref.error}")
        else:
            cr = "OK!" if declared else "ok"
            if declared:
                suite.append(f"{where}: {REF_ENGINE} compiles, the case declares a failure")
        if c.expect is not None and exp.error is not None:
            suite.append(f"{where}: the expected result of the documented deviation fails: {exp.error}")
        elif isinstance(c.expect, FromInputs) and ref.error is None and not same(exp, ref):
            suite.append(f"{where}: emulation {fmt_inputs(c.expect.inputs)} differs from {REF_ENGINE} "
                         f"where that compiles: {first_diff(exp.records, ref.records)}")
        cells = []
        for e in engines:
            if e == REF_ENGINE:
                got = runs[(e, c.name, inputs, "self")].result
                want = ref
            else:
                got = runs[(e, c.name, inputs + extra, "")].result
                want = exp
            status, msg = judge(got, ref, want)
            counts[e][status] += 1
            cells.append(status)
            if status in ("DIFF", "ERR"):
                problems.append((where, e, status, msg, got, want))
            elif status == "DEV":
                dev_cases[c.name] = c.expect.why
        print(f"{c.name:<{wc}}  {fmt_inputs(inputs):<{wi}}  {cr:<5}"
              + "".join(f"  {s:<{w}}" for s, w in zip(cells, widths)))

    print()
    if dev_cases:
        print("Documented deviations matched (DEV):")
        for name, why in dev_cases.items():
            print(f"  {name}: {why}")
        print()
    if problems:
        print("Problems (DIFF: first differing record; ERR: first error line):")
        for where, e, status, msg, got, want in problems:
            print(f"  {where} | {e} | {status} {msg}")
            if args.verbose and status == "DIFF" and got.records is not None and want.records is not None:
                print(f"      got:      {json.dumps(got.records, ensure_ascii=False)}")
                print(f"      expected: {json.dumps(want.records, ensure_ascii=False)}")
        print()
    if suite:
        print("Suite problems (current-release, an oracle or an emulation did not behave as the case declares):")
        for s in suite:
            print(f"  {s}")
        print()

    print("Summary:")
    for e in engines:
        k = counts[e]
        print(f"  {e:<{max(widths)}}  ok {k['ok']:>4}  DEV {k['DEV']:>3}  DIFF {k['DIFF']:>3}  ERR {k['ERR']:>3}")
    ok = not problems and not suite and not oracle_missing
    if args.keep:
        print(f"outputs kept in {outdir}")
    else:
        shutil.rmtree(outdir, ignore_errors=True)
    print(f"RESULT: {'OK' if ok else 'FAIL'} - {len(runs)} runs in {elapsed:.0f}s")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
