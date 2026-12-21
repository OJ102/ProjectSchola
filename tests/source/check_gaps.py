"""Issue #8 T2: `gap` command, gaps in `review`, gaps in vault progress.md. Black-box: only the CLI and files.

Usage: python3 -I tests/source/check_gaps.py <root> <work_dir>
Prints `ok <name>` / `FAIL <name> :: <detail>` / `skip <name> :: <reason>`.
"""
import copy
import datetime
import json
import os
import re
import shutil
import subprocess
import sys

ROOT = os.path.abspath(sys.argv[1])
WORK = os.path.abspath(sys.argv[2])
BR = os.path.join(ROOT, "hooks", "source-brief.sh")
ING = os.path.join(ROOT, "hooks", "source-ingest.sh")
TODAY = datetime.date.today().isoformat()
OLD = "2026-01-01"

SRC = os.path.join(WORK, "src")
VAULT = os.path.join(WORK, "vault")
BIN = os.path.join(WORK, "bin")  # empty dir: no `claude` on PATH
for d in (SRC, VAULT, BIN):
    os.makedirs(d, exist_ok=True)
ENV = {k: v for k, v in os.environ.items() if not k.startswith(("SCHOLA_", "OBSIDIAN_"))}
ENV.update(SCHOLA_OFFLINE="1", SCHOLA_SOURCES_DIR=SRC, OBSIDIAN_VAULT_PATH=VAULT,
           SCHOLA_HOME=os.path.join(WORK, "home"), LC_ALL="en_US.UTF-8")
# keep python/bash/pdflatex reachable but make sure no `claude` is
ENV["PATH"] = os.pathsep.join(p for p in ENV.get("PATH", "").split(os.pathsep)
                              if p and not os.path.exists(os.path.join(p, "claude")))


def o(name, cond, detail=""):
    print(("ok " if cond else "FAIL ") + name + ("" if cond else f" :: {detail}"))
    return bool(cond)


def skip(name, why):
    print(f"skip {name} :: {why}")


def run(*args):
    r = subprocess.run(["bash", BR, *args], capture_output=True, text=True, env=ENV, timeout=120)
    return r.returncode, r.stdout, r.stderr


def gap(slug, uid, node, what, outcome):
    return run("gap", slug, uid, "--node", node, "--what", what, "--outcome", outcome)


def pj(slug):
    p = os.path.join(SRC, slug, "progress.json")
    return json.load(open(p)) if os.path.exists(p) else {"units": {}}


def pj_write(slug, data):
    json.dump(data, open(os.path.join(SRC, slug, "progress.json"), "w"))


def pmd_path(slug):
    return os.path.join(VAULT, "sources", slug, "progress.md")


def pmd(slug):
    p = pmd_path(slug)
    return open(p, encoding="utf-8").read() if os.path.exists(p) else ""


def gaps(slug, uid):
    return (pj(slug).get("units", {}).get(uid) or {}).get("gaps") or []


def reset(slug):
    for p in (os.path.join(SRC, slug, "progress.json"), pmd_path(slug)):
        if os.path.exists(p):
            os.remove(p)


def snap(slug):
    p = os.path.join(SRC, slug, "progress.json")
    return (open(p, "rb").read() if os.path.exists(p) else None, pmd(slug).encode())


def force_due(slug, uid, date=OLD):
    d = pj(slug)
    d["units"][uid]["next_due"] = date
    pj_write(slug, d)


def done(slug, uid, score="4/5", due=OLD):
    assert run("mark", slug, uid, "done", "--score", score)[0] == 0
    force_due(slug, uid, due)


def blocks(out):
    """{unit-id: [lines]} of the '## Due review gaps' section, in printed order; None if absent."""
    m = re.search(r"\n## Due review gaps \(ask these first\):\n(.*?)(?=\n## |\Z)", "\n" + out, re.S)
    if not m:
        return None
    res, cur = [], None
    for l in m.group(1).splitlines():
        h = re.match(r"### (u\d+) \(", l)
        if h:
            cur = (h.group(1), [])
            res.append(cur)
        elif cur and l.startswith("- "):
            cur[1].append(l)
    return res


# --- setup ---------------------------------------------------------------------------------------------
_u = subprocess.run(["bash", BR], capture_output=True, text=True, env=ENV)
if "brief.py gap" not in (_u.stdout + _u.stderr):
    skip("gaps", "no gap command")
    sys.exit(0)


def ingest(pdf, slug):
    r = subprocess.run(["bash", ING, pdf, "--slug", slug], capture_output=True, text=True, env=ENV, timeout=600)
    return r.returncode == 0, (r.stdout + r.stderr)[-300:]


ok_gp, why = ingest(os.path.join(ROOT, "tests/fixtures/book-labels.pdf"), "gp")
if not o("setup: gp ingests", ok_gp, why):
    sys.exit(0)
GP = [u["id"] for u in json.load(open(os.path.join(SRC, "gp", "units.json")))]
U = GP[0]

GL = []
lb = os.path.join(WORK, "lb")
if shutil.which("pdflatex", path=os.environ.get("PATH")):
    os.makedirs(lb, exist_ok=True)
    subprocess.run([sys.executable, "-I", os.path.join(ROOT, "tests/source/make_longbook.py"), f"{lb}/lb.tex"], check=False, env=ENV)
    for _ in (1, 2):
        subprocess.run(["pdflatex", "-interaction=nonstopmode", "lb.tex"], cwd=lb, capture_output=True, env=os.environ)
    if os.path.exists(f"{lb}/lb.pdf"):
        okl, why = ingest(f"{lb}/lb.pdf", "gl")
        if okl:
            GL = [u["id"] for u in json.load(open(os.path.join(SRC, "gl", "units.json")))]
        else:
            o("setup: gl ingests", False, why)
if len(GL) < 3:
    skip("gl cases (R2 R3 P1 D6 I5)", "needs pdflatex and a 3-unit longbook")

# --- G: happy path -------------------------------------------------------------------------------------
reset("gp")
rc, out, err = gap("gp", U, "N", "W", "retaught")
o("G1 exit 0 + exactly one stdout line", rc == 0 and out == f"{U}: gap saved (retaught)\n", f"rc={rc} out={out!r} err={err[:150]!r}")
o("G1 progress.json entry", gaps("gp", U) == [{"node": "N", "what": "W", "outcome": "retaught", "date": TODAY}], gaps("gp", U))
md = pmd("gp")
o("G3 progress.md has ## Gaps, header and row", "## Gaps" in md and "| Unit | Node | Gap | Outcome |" in md and f"| {U} | N | W | retaught |" in md, md[-400:])
o("G3 ## Gaps after ## Review queue", "## Review queue" in md and "## Gaps" in md and md.index("## Review queue") < md.index("## Gaps"), md[-400:])
rc, out, err = gap("gp", U, "N2", "W2", "known")
o("G2 known: stdout + appended after G1", rc == 0 and out == f"{U}: gap saved (known)\n" and [g["node"] for g in gaps("gp", U)] == ["N", "N2"]
  and gaps("gp", U)[1]["outcome"] == "known", f"{out!r} {gaps('gp', U)}")

reset("gp")
run("mark", "gp", U, "started")
md = pmd("gp")
i = md.find("## Gaps")
o("G4 fresh store: 'No gaps saved yet.' and no gaps table", i >= 0 and "No gaps saved yet." in md[i:] and "| Unit | Node | Gap | Outcome |" not in md, md[-300:])
o("G4 no gaps key (or empty) in progress.json", not gaps("gp", U), pj("gp"))

# --- E: errors, nothing written ------------------------------------------------------------------------
reset("gp")
run("mark", "gp", U, "started")
S0 = snap("gp")
_, _, mark_err = run("mark", "nosuch", U, "done")


def err_case(name, args, want_err=None):
    rc, out, err = run(*args)
    same = snap("gp") == S0
    o(f"E {name}: non-zero, stderr message, nothing written", rc != 0 and err.strip() != "" and "gap saved" not in out and same,
      f"rc={rc} err={err[:120]!r} out={out[:60]!r} unchanged={same}")
    if want_err is not None:
        o(f"E {name}: stderr equals `mark nosuch` stderr", err == want_err, f"gap={err!r} mark={want_err!r}")


A = ["--node", "N", "--what", "W", "--outcome", "known"]
err_case("E1 unknown slug", ["gap", "nosuch", U, *A], mark_err)
err_case("E2 unknown unit", ["gap", "gp", "u999", *A])
err_case("E3 missing --node", ["gap", "gp", U, "--what", "W", "--outcome", "known"])
err_case("E4 missing --what", ["gap", "gp", U, "--node", "N", "--outcome", "known"])
err_case("E5 missing --outcome", ["gap", "gp", U, "--node", "N", "--what", "W"])
for v, lab in (("", "empty"), ("   ", "spaces"), ("\t\n", "tab-newline")):
    err_case(f"E6 node {lab}", ["gap", "gp", U, "--node", v, "--what", "W", "--outcome", "known"])
    err_case(f"E7 what {lab}", ["gap", "gp", U, "--node", "N", "--what", v, "--outcome", "known"])
for v in ("maybe", "Retaught", "KNOWN", ""):
    err_case(f"E8 outcome {v!r}", ["gap", "gp", U, "--node", "N", "--what", "W", "--outcome", v])
err_case("E9 path-like slug", ["gap", "../x", U, *A])

# --- I: status / schedule invariants -------------------------------------------------------------------
SCHED = ("status", "score", "note", "next_due", "interval_days", "reps", "last_reviewed")


def sched(slug, uid):
    e = pj(slug).get("units", {}).get(uid) or {}
    return {k: e.get(k, "<absent>") for k in SCHED}


for name, setup in (("I1 fresh unit", None), ("I2 started", ["mark", "gp", U, "started"]),
                    ("I3 done 4/5 + note", ["mark", "gp", U, "done", "--score", "4/5", "--note", "x"]),
                    ("I4 skipped", ["mark", "gp", U, "skipped"])):
    reset("gp")
    if setup:
        run(*setup)
    before = sched("gp", U)
    rc, out, err = gap("gp", U, "N", "W", "retaught")
    after = sched("gp", U)
    o(f"{name}: gap ok and schedule/status fields unchanged", rc == 0 and before == after, f"rc={rc} {before} -> {after} {err[:100]}")

if len(GL) >= 3:
    reset("gl")
    run("mark", "gl", GL[0], "done", "--score", "3/5")
    run("mark", "gl", GL[1], "started")
    before = pj("gl")
    rc, _, _ = gap("gl", GL[2], "N", "W", "known")
    after = pj("gl")
    other_same = all(before["units"].get(k) == after["units"].get(k) for k in before["units"])
    top_same = {k: v for k, v in before.items() if k != "units"} == {k: v for k, v in after.items() if k != "units"}
    o("I5 other units and top-level keys untouched", rc == 0 and other_same and top_same, f"{before} -> {after}")

# --- C: cleaning and caps ------------------------------------------------------------------------------
reset("gp")
gap("gp", U, "n1", "a\n  b\t\tc", "known")
o("C1 whitespace collapsed to one line", [g["what"] for g in gaps("gp", U)] == ["a b c"], gaps("gp", U))
reset("gp")
gap("gp", U, "no\u202ede\x07X", "wh\u202eat\x07Y", "known")
g = (gaps("gp", U) or [{}])[0]
o("C2 bidi/control chars removed, letters kept", g.get("node") == "nodeX" and g.get("what") == "whatY", g)
reset("gp")
gap("gp", U, "n", 'see [[cite:p0001.1 "x"]] here', "known")
g = (gaps("gp", U) or [{"what": ""}])[0]
o("C3 citation syntax neutralized in stored what", g["what"] != "" and "[[cite:" not in g["what"], g)
o("C3 no [[cite: in progress.md", "[[cite:" not in pmd("gp"), pmd("gp")[-300:])
reset("gp")
gap("gp", U, "n" * 300, "w" * 500, "known")
g = (gaps("gp", U) or [{"node": "", "what": ""}])[0]
o("C4 node capped at 120 (and not empty)", 0 < len(g["node"]) <= 120, len(g["node"]))
o("C5 what capped at 200 (and not empty)", 0 < len(g["what"]) <= 200, len(g["what"]))
reset("gp")
gap("gp", U, "a|b", "c|d", "known")
rows = [l for l in pmd("gp").split("## Gaps")[-1].splitlines() if l.startswith(f"| {U} |")]
cells = [c for c in rows[0].strip().strip("|").split("|")] if rows else []
o("C6 '|' rendered '/' and row has exactly 4 cells", len(rows) == 1 and len(cells) == 4 and "a/b" in rows[0] and "c/d" in rows[0], rows)

# --- D: duplicates -------------------------------------------------------------------------------------
reset("gp")
gap("gp", U, "Bayes Rule", "skipped the prior", "known")
gap("gp", U, "  bayes   RULE ", "SKIPPED the  prior", "known")
o("D1 case/space-insensitive dup adds no entry", len(gaps("gp", U)) == 1, gaps("gp", U))
reset("gp")
gap("gp", U, "n", "w", "known")
_, out, _ = gap("gp", U, "n", "w", "retaught")
o("D2 known then retaught -> single retaught, stdout (retaught)", [g["outcome"] for g in gaps("gp", U)] == ["retaught"] and out == f"{U}: gap saved (retaught)\n", (gaps("gp", U), out))
reset("gp")
gap("gp", U, "n", "w", "retaught")
_, out, _ = gap("gp", U, "n", "w", "known")
o("D3 retaught then known stays retaught, stdout prints merged (retaught)", [g["outcome"] for g in gaps("gp", U)] == ["retaught"] and out == f"{U}: gap saved (retaught)\n", (gaps("gp", U), out))
reset("gp")
gap("gp", U, "n", "w", "known")
d = pj("gp")
d["units"][U]["gaps"][0]["date"] = OLD
pj_write("gp", d)
_, out, _ = gap("gp", U, "n", "w", "known")
gl_ = gaps("gp", U)
o("D4 known+known stays known, date today, stdout (known)", len(gl_) == 1 and gl_[0]["outcome"] == "known" and gl_[0]["date"] == TODAY and out == f"{U}: gap saved (known)\n", (gl_, out))
reset("gp")
gap("gp", U, "n", "w", "known")
gap("gp", U, "n2", "w", "known")
gap("gp", U, "n", "w2", "known")
o("D5 different node or different what -> 3 entries", len(gaps("gp", U)) == 3, gaps("gp", U))
if len(GL) >= 3:
    reset("gl")
    gap("gl", GL[0], "n", "w", "known")
    gap("gl", GL[1], "n", "w", "known")
    o("D6 same node+what on another unit is not a dup", len(gaps("gl", GL[0])) == 1 and len(gaps("gl", GL[1])) == 1, pj("gl"))

reset("gp")
for n in ("A", "B", "C"):
    gap("gp", U, n, "w", "known")
gap("gp", U, "a", "W", "known")
o("D7 dup moves to end: order B, C, A", [g["node"].upper() for g in gaps("gp", U)] == ["B", "C", "A"], gaps("gp", U))
rows = [l.split("|")[2].strip().upper() for l in pmd("gp").split("## Gaps")[-1].splitlines() if l.startswith(f"| {U} | ")]
o("D7 progress.md rows follow the new order", rows == ["B", "C", "A"], rows)
done("gp", U)
b = blocks(run("review", "gp")[1])
o("D7 review known group follows the new order", b is not None and [l.split("] ")[1].split(":")[0].upper() for l in b[0][1]] == ["B", "C", "A"], b)
reset("gp")
for i in range(50):
    gap("gp", U, f"k{i}", "w", "known")
gap("gp", U, "k0", "w", "known")
gap("gp", U, "new", "w", "known")
ns = [g["node"] for g in gaps("gp", U)]
o("D8 at cap: dup A survives, B evicted", len(ns) == 50 and "k0" in ns and "k1" not in ns and ns[-1] == "new" and ns[-2] == "k0", (len(ns), ns[:2], ns[-2:]))

# --- K: cap 50 -----------------------------------------------------------------------------------------
reset("gp")
gap("gp", U, "r-first", "w", "retaught")
for i in range(49):
    gap("gp", U, f"k{i}", "w", "known")
rc, _, _ = gap("gp", U, "k-new", "w", "known")
ns = [g["node"] for g in gaps("gp", U)]
o("K1 cap 50: retaught kept, oldest known dropped, new last",
  rc == 0 and len(ns) == 50 and ns[0] == "r-first" and "k0" not in ns and ns[-1] == "k-new" and "k1" in ns, f"len={len(ns)} first={ns[:2]} last={ns[-1:]}")
reset("gp")
for i in range(50):
    gap("gp", U, f"r{i}", "w", "retaught")
gap("gp", U, "r-new", "w", "retaught")
ns = [g["node"] for g in gaps("gp", U)]
o("K2 all-retaught cap: oldest dropped, new last", len(ns) == 50 and "r0" not in ns and ns[0] == "r1" and ns[-1] == "r-new", f"len={len(ns)} {ns[:2]} {ns[-1:]}")
before = [g["node"] for g in gaps("gp", U)]
gap("gp", U, "r10", "w", "retaught")
after = [g["node"] for g in gaps("gp", U)]
o("K3 dup at cap drops nothing", len(after) == 50 and sorted(before) == sorted(after), f"{len(after)} dropped={set(before) - set(after)}")

# --- R: review output ----------------------------------------------------------------------------------
reset("gp")
rc_fp, _, err_fp = run("fastpath", "gp", U)
o("R setup: fastpath caches a brief (quiz seeds exist)", rc_fp == 0 and os.path.exists(os.path.join(SRC, "gp", "briefs", f"{U}.md")), f"rc={rc_fp} {err_fp[:150]}")
rc, base_none, _ = run("review", "gp")
done("gp", U)
rc, base_review, _ = run("review", "gp")
rc, base_all, _ = run("review", "gp", "--all")
gap("gp", U, "N-known", "W-known", "known")
gap("gp", U, "N-re", "W-re", "retaught")
rc, rv, err = run("review", "gp")
b = blocks(rv)
lines = b[0][1] if b else []
o("R1 gaps section, unit block, retaught above known",
  rc == 0 and b is not None and [x[0] for x in b] == [U] and lines == ["- [retaught] N-re: W-re", "- [known] N-known: W-known"], f"rc={rc} blocks={b} err={err[:100]}")
gi, qi = rv.find("## Due review gaps (ask these first):"), rv.find("## Due review quiz seeds:")
o("R1 gaps section before quiz seeds", gi >= 0 and qi > gi, f"gaps@{gi} seeds@{qi}")
seeds = rv[qi:] if qi >= 0 else ""
o("R1 quiz seeds section has real seed content after the gaps", f"### {U} (" in seeds and len(seeds.strip().splitlines()) > 2, seeds[:200])
o("R1 format ^- [(retaught|known)] N: W$", bool(lines) and all(re.match(r"^- \[(retaught|known)\] .+: .+$", l) for l in lines), lines)
o("R1 block header is '### u001 ('", f"\n### {U} (" in rv, rv[-300:])
rc, rva, _ = run("review", "gp", "--all")
o("R10 --all prints same gaps section", blocks(rva) == b, blocks(rva))
rest = re.sub(r"\n## Due review gaps \(ask these first\):\n.*?(?=\n## |\Z)", "", "\n" + rv, flags=re.S).lstrip("\n")
o("R9 with gaps, rest of review output equals baseline", rest == base_review, f"{rest[:200]!r} vs {base_review[:200]!r}")
# R5: not due
force_due("gp", U, "2999-01-01")
rc, rv, _ = run("review", "gp")
rc, rva, _ = run("review", "gp", "--all")
o("R5 not-due unit with gaps: no gaps block (review and --all)", blocks(rv) is None and blocks(rva) is None, (blocks(rv), blocks(rva)))
# R7: no due unit has gaps; compare to a store without gaps
reset("gp")
done("gp", U)
rc, clean, _ = run("review", "gp")
o("R7 no gaps saved: section absent and output equals the pre-gap baseline", blocks(clean) is None and clean == base_review, f"{clean[:200]!r}")
o("R9 baseline still has table and seeds header", "# Review queue for gp" in clean and "id | where | due | interval | reps | score" in clean, clean[:200])
# R8: brief not cached
bf = os.path.join(SRC, "gp", "briefs", f"{U}.md")
for _f in (bf, os.path.join(SRC, "gp", "briefs", f"{U}.verify.json")):
    if os.path.exists(_f):
        os.remove(_f)
o("R8 precondition: no cached brief", not os.path.exists(bf), bf)
gap("gp", U, "n", "w", "known")
rc, rv, _ = run("review", "gp")
o("R8 gaps section printed without a cached brief", blocks(rv) is not None and len(blocks(rv)[0][1]) == 1, rv[-300:])
# R6: due unit without gaps (multi-unit)
if len(GL) >= 3:
    reset("gl")
    a, b_, c = GL[:3]
    done("gl", a, due="2026-01-01")
    done("gl", b_, due="2026-02-01")
    gap("gl", a, "ka", "wa", "known")
    gap("gl", b_, "rb", "wb", "retaught")
    rc, rv, _ = run("review", "gl")
    ids = [x[0] for x in blocks(rv) or []]
    o("R2 retaught unit (due later) before known-only unit (due earlier)", ids == [b_, a], ids)
    reset("gl")
    done("gl", a, due="2026-02-01")
    done("gl", c, due="2026-01-01")
    gap("gl", a, "ka", "wa", "known")
    gap("gl", c, "kc", "wc", "known")
    ids = [x[0] for x in blocks(run("review", "gl")[1]) or []]
    o("R3 known-only units in due-date order", ids == [c, a], ids)
    reset("gl")
    done("gl", a, due="2026-02-01")
    done("gl", c, due="2026-01-01")
    gap("gl", a, "ra", "wa", "retaught")
    gap("gl", c, "rc", "wc", "retaught")
    ids = [x[0] for x in blocks(run("review", "gl")[1]) or []]
    o("R3 retaught units in due-date order", ids == [c, a], ids)
    reset("gl")
    done("gl", a, due="2026-01-01")
    done("gl", b_, due="2026-01-02")
    gap("gl", b_, "kb", "wb", "known")
    ids = [x[0] for x in blocks(run("review", "gl")[1]) or []]
    o("R6 due unit without gaps gets no block", ids == [b_], ids)
reset("gp")
done("gp", U)
for n, oc in (("k1", "known"), ("r1", "retaught"), ("k2", "known"), ("r2", "retaught")):
    gap("gp", U, n, "w", oc)
b = blocks(run("review", "gp")[1])
o("R4 within unit: retaught first then known, each oldest first",
  b is not None and [l.split("] ")[1].split(":")[0] for l in b[0][1]] == ["r1", "r2", "k1", "k2"], b)

# --- P: progress.md ------------------------------------------------------------------------------------
if len(GL) >= 3:
    reset("gl")
    gap("gl", GL[2], "n3", "w", "known")
    gap("gl", GL[0], "n1", "w", "known")
    rows = [l for l in pmd("gl").splitlines() if re.match(r"\| u\d+ \| n\d \|", l)]
    ids = [r.split("|")[1].strip() for r in rows]
    o("P1 rows in unit-map order (u001 before u003)", ids == [GL[0], GL[2]], ids)
reset("gp")
for n in ("first", "second", "third"):
    gap("gp", U, n, "w", "known")
nodes = [l.split("|")[2].strip() for l in pmd("gp").splitlines() if l.startswith(f"| {U} | ") and "| known |" in l]
gap("gp", U, "first", "w", "known")
nodes2 = [l.split("|")[2].strip() for l in pmd("gp").splitlines() if l.startswith(f"| {U} | ") and "| known |" in l]
o("P2 rows oldest first", nodes == ["first", "second", "third"], nodes)
o("P2 updated dup becomes the last row", nodes2 == ["second", "third", "first"], nodes2)
reset("gp")
run("mark", "gp", U, "started")
m0 = pmd("gp")
gap("gp", U, "n", "w", "known")
m1 = pmd("gp")
o("P3 progress.md rewritten by gap alone", m1 != m0 and "| n | w | known |" in m1, m1[-300:])
o("P4 sections before ## Gaps unchanged by gap", m1.split("## Gaps")[0] == m0.split("## Gaps")[0], (m0.split("## Gaps")[0][-200:], m1.split("## Gaps")[0][-200:]))
