#!/bin/bash
# Issue #5: static checks on skills/teach/SKILL.md (T1 "Writing explanations", T2 feedback cadence)
# and hooks/source/librarian-prompt.md (T3 phrasing). Every check runs on its section text, not the whole file.
# Prints "ok <name>" / "FAIL <name> :: <detail>" lines (tests/run.sh tallies them). Standalone: bash tests/test_readability_docs.sh
# SKILL_FILE=<path> / PROMPT_FILE=<path> check scratch copies (mutation proof: delete a check's sentence, it must FAIL).
# BASE_REF (default 5daeb6c) is the commit before issue #5; "unchanged" checks read it with `git show`.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
export ROOT
export SKILL_FILE="${SKILL_FILE:-$ROOT/skills/teach/SKILL.md}"
export PROMPT_FILE="${PROMPT_FILE:-$ROOT/hooks/source/librarian-prompt.md}"
export BASE_REF="${BASE_REF:-5daeb6c}"
exec python3 -I - <<'PY'
import os, re, subprocess, sys

ROOT = os.environ["ROOT"]; SKILL = os.environ["SKILL_FILE"]; PROMPT = os.environ["PROMPT_FILE"]; BASE = os.environ["BASE_REF"]
NF = 0
def ok(n): print("ok " + n)
def bad(n, d):
    global NF; NF += 1; print("FAIL %s :: %s" % (n, str(d).replace("\n", " | ")))
def check(n, miss):
    (ok(n) if not miss else bad(n, miss))

def rd(p):
    try:
        return open(p, encoding="utf-8").read()
    except OSError as e:
        print("FAIL setup :: cannot read %s: %s" % (p, e)); sys.exit(1)
def base(path):
    r = subprocess.run(["git", "-C", ROOT, "show", "%s:%s" % (BASE, path)], capture_output=True, text=True)
    if r.returncode: print("FAIL setup :: git show %s:%s: %s" % (BASE, path, r.stderr.strip())); sys.exit(1)
    return r.stdout

S = rd(SKILL); P = rd(PROMPT)
SL = S.split("\n"); PL = P.split("\n")
flat = lambda t: re.sub(r"\s+", " ", t)
I = re.I
NEG = r"\b(?:never|not|no|without|don.t|doesn.t|can.t|cannot)\b"

def heading_level(l):
    m = re.match(r"(#+) ", l); return len(m.group(1)) if m else 0
def section(lines, head_re, strict_start=True):
    """Lines from the first heading matching head_re up to the next heading of same or higher level."""
    for i, l in enumerate(lines):
        lv = heading_level(l)
        if lv and re.search(head_re, l, I):
            j = i + 1
            while j < len(lines) and not (heading_level(lines[j]) and heading_level(lines[j]) <= lv): j += 1
            return lines[i:j]
    return []
def miss(text, *pats):
    """Return list of patterns (regex, case-insens) NOT found in text."""
    return [p for p in pats if not re.search(p, text, I)]
def fmt(m): return ("missing pattern(s): " + " ".join("[%s]" % p for p in m)) if m else ""
def need(n, text, *pats, empty="section not found"):
    if not text.strip(): bad(n, empty); return
    check(n, fmt(miss(text, *pats)))
def order(text, *pats):
    """Each pattern must match, strictly after the previous pattern's match start."""
    pos = -1
    for p in pats:
        m = re.search(p, text[pos + 1:], I) if pos >= -1 else None
        if not m: return "pattern [%s] not found after offset %d" % (p, pos)
        pos = pos + 1 + m.start()
    return ""

# ---------------------------------------------------------------- T1
WEL = section(SL, r"^#+ .*Writing explanations")
WE = flat("\n".join(WEL))
nheads = [i for i, l in enumerate(SL) if re.match(r"#+ .*Writing explanations", l)]
proc = next((i for i, l in enumerate(SL) if re.match(r"## The process", l)), None)
ph1 = next((i for i, l in enumerate(SL) if re.match(r"### Phase 1", l)), None)
if len(nheads) == 1 and proc is not None and ph1 is not None and proc < nheads[0] < ph1:
    ok("T1.1 one 'Writing explanations' heading, after '## The process', before '### Phase 1'")
else:
    bad("T1.1 one 'Writing explanations' heading, after '## The process', before '### Phase 1'", "heading lines=%s process=%s phase1=%s" % ([n + 1 for n in nheads], proc, ph1))

LABELS = ["Action-first syntax", "No skipped steps", "Micro-grounding", "Causal connectors", "Signal and segment"]
lab_re = [r"\*\*" + re.escape(x) for x in LABELS]
check("T1.2 all five bold labels inside the section", [x for x, r in zip(LABELS, lab_re) if not re.search(r, WE)] if WE else "section not found")

def rule(i):
    """Text of rule i: from its label line up to the next rule's label line (or end of section)."""
    start = next((k for k, l in enumerate(WEL) if re.search(lab_re[i], l)), None)
    if start is None: return ""
    end = len(WEL)
    for k in range(start + 1, len(WEL)):
        if any(re.search(r, WEL[k]) for j, r in enumerate(lab_re) if j != i): end = k; break
    return flat("\n".join(WEL[start:end]))
R = [rule(i) for i in range(5)]

need("T1.3 action-first: nominalization/zombie noun, active verbs, entity as subject, before/after pair", R[0],
     r"nominali[sz]ation|zombie noun", r"active (verb|voice)", r"subject", r"before.{0,400}(→|\bafter\b)|(→|->)",
     empty="no Action-first rule found")
need("T1.4 no skipped steps: intermediate why/how stated before the jump", R[1],
     r"\bwhy\b", r"\bhow\b", r"intermediate|between", r"\bbefore\b", r"jump|skip", empty="no 'No skipped steps' rule found")
need("T1.5 micro-grounding: tiny concrete instance before the definition/equation/rule; terms built from a tiny example", R[2],
     r"numbers|2.?3 element|analogy|instance", r"\bbefore\b[^.]{0,80}(definition|equation|rule)|(definition|equation|rule)[^.]{0,80}\bafter\b",
     r"tiny|small", r"term", empty="no Micro-grounding rule found")
if not R[3]: bad("T1.6a causal connectors: at least 3 listed", "no Causal connectors rule found")
else:
    conns = [c for c in [r"\bbecause\b", r"\bso\b", r"which causes", r"which forces", r"in contrast to", r"\btherefore\b"] if re.search(c, R[3], I)]
    check("T1.6a causal connectors: at least 3 listed", "" if len(conns) >= 3 else "only %d of 6 connectors: %s" % (len(conns), conns))
need("T1.6b connectors never invent causation (negation + invent + caus in one sentence)", R[3],
     NEG + r"[^.]{0,120}invent[^.]{0,120}caus|invent[^.]{0,80}caus[^.]{0,80}" + NEG, empty="no Causal connectors rule found")
need("T1.7a signal/segment: one mechanism per paragraph or bullet", R[4], r"one mechanism", r"paragraph|bullet", empty="no Signal and segment rule found")
need("T1.7b signal/segment: bold only contrast pairs or the one key term, never whole sentences", R[4],
     r"\bbold", r"contrast", r"key term", NEG + r"[^.]{0,60}whole sentence|whole sentences?[^.]{0,40}" + NEG, empty="no Signal and segment rule found")
need("T1.7c signal/segment: own markdown table per matrix/grid, never slash-separated rows", R[4],
     r"own (markdown )?table|table of its own", r"matrix|grid", NEG + r"[^.]{0,60}slash|slash[^.]{0,60}" + NEG, empty="no Signal and segment rule found")

dens = [s for s in re.split(r"(?<=[.!?:;])\s+", WE) if re.search(r"\b(no|never)\b", s, I) and re.search(r"drop", s, I)]
dwords = ["term", "definition", "equation", "notation", "caveat"]
best = max((sum(1 for w in dwords if re.search(w, s, I)) for s in dens), default=0)
if not WE: bad("T1.8 density preserved: no term/definition/equation/notation/caveat dropped (>=4 named, negation, 'drop')", "section not found")
else: check("T1.8 density preserved: no term/definition/equation/notation/caveat dropped (>=4 named, negation, 'drop')",
            "" if best >= 4 and re.search(r"density|content|preserv", WE, I) else "best sentence names %d of 5 words (need >=4 with no/never + drop)" % best)
need("T1.9a faithfulness: source mode, verbatim text in quotation marks before [[cite:", WE,
     r"source mode", r"verbatim", r"quotation marks|[\"“”]", r"\[\[cite:")
need("T1.9b faithfulness: rephrasing never changes what the book claims", WE,
     r"rephras\w*[^.]{0,60}(never|not)[^.]{0,60}(chang|alter)|(never|not)[^.]{0,40}chang\w*[^.]{0,40}(book|source)[^.]{0,20}claim")
def sent_need(n, text, *pats):
    if not text.strip(): bad(n, "section not found"); return
    ss = [x for x in re.split(r"(?<=[.!?])\s+", text)]
    check(n, "" if any(not miss(x, *pats) for x in ss) else "no single sentence matches all of: " + " ".join("[%s]" % q for q in pats))
sent_need("T1.10a edge: content with no formal definition/equation still gets an example first", WE,
          r"no (formal )?(definition|equation)|without (a )?(formal )?(definition|equation)", r"example|micro-?grounding")
sent_need("T1.10b edge: foundational truths get an instance, never a caveat", WE,
          r"foundational|unconditional", r"instance|example", r"(never|no|not|without)\b[^.]{0,40}caveat|caveat[^.]{0,40}(never|not)\b")
sent_need("T1.10c edge: style rules never override option construction; options stay bare, parallel claims", WE,
          r"(never|not|no)\b[^.]{0,40}overrid\w*[^.]{0,80}option|option[^.]{0,80}(never|not)[^.]{0,20}overrid", r"\bbare\b", r"parallel")

S2 = []
on = False
for l in SL:
    if not on and re.match(r"\s*2\.\s.*Establish", l): on = True; S2.append(l); continue
    if on and (re.match(r"\s*3\.\s", l) or heading_level(l)): break
    if on: S2.append(l)
S2 = flat("\n".join(S2))
need("T1.11a step 2 Establish: worked example/micro-grounding before the definition or general statement", S2,
     r"(worked example|micro.?grounding)[^.]{0,200}before[^.]{0,100}(definition|general (statement|form))", empty="step 2 Establish not found")
need("T1.11b step 2 Establish references 'Writing explanations'", S2, r"Writing explanations", empty="step 2 Establish not found")

nums = {}
for n, nm in [(1, "Motivate"), (2, "Establish"), (3, "Connect"), (4, "Quiz-check"), (5, "Explain it back")]:
    nums[n] = next((i for i, l in enumerate(SL) if re.match(r"\s*%d\.\s.*%s" % (n, nm), l, I)), None)
vals = [nums[k] for k in range(1, 6)]
check("T1.12a steps 1-5 keep numbers and names, in order", "" if None not in vals and vals == sorted(vals) else "line numbers %s" % vals)
check("T1.12b loop string 'motivate → establish → connect → quiz-check → explain it back' present",
      "" if re.search(r"motivate → establish → connect → quiz-check → explain it back", S, I) else "missing")
r = subprocess.run(["bash", os.path.join(ROOT, "tests/test_explain_back_docs.sh")], capture_output=True, text=True, env=dict(os.environ))
fl = [l for l in r.stdout.splitlines() if l.startswith("FAIL")]
check("T1.13 tests/test_explain_back_docs.sh prints no FAIL line", "; ".join(fl) if fl else ("" if r.stdout.count("ok ") > 10 else "explain-back script printed <=10 ok lines: " + r.stdout[:200]))

# ---------------------------------------------------------------- T2
WLS = section(SL, r"^#+ What the learner can see")
CADL = []
for i, l in enumerate(WLS):
    if re.match(r"\s*[-*] ", l) and re.search(r"cadence", l, I):
        CADL.append(l)
        for k in range(i + 1, len(WLS)):
            if re.match(r"\s*[-*] ", WLS[k]) or heading_level(WLS[k]) or not WLS[k].strip(): break
            CADL.append(WLS[k])
        break
CAD = flat("\n".join(CADL))
mini = [l for l in SL if re.search(r"mini.explanation", l, I) and not re.search(r"cadence", l, I)]
check("T2.1 'mini explanation' gone, or only on lines that say 'cadence'", "; ".join(mini) if mini else "")
if not CAD: bad("T2.2 cadence order: verdict+mechanism, then why the pick breaks, then link forward", "no cadence bullet in 'What the learner can see'")
else: check("T2.2 cadence order: verdict+mechanism, then why the pick breaks, then link forward",
            order(CAD, r"verdict|right or wrong", r"why (the|his|her) (pick|chosen|option|choice)|misconception|breaks|fails", r"link forward|next node"))
need("T2.3 right answer: the most tempting distractor is covered", CAD,
     r"(right|correct)[^.]{0,200}tempting distractor|tempting distractor[^.]{0,120}(right|correct)", empty="no cadence bullet")
need("T2.4a wrong quiz-check: part 3 names the fix before moving on", CAD,
     r"wrong[^.]{0,120}quiz-check[^.]{0,200}\bfix", r"before (moving on|advancing|the next)", empty="no cadence bullet")
check("T2.4b the existing 'stop and fix it' rule is still in the file", "" if re.search(r"stop and fix", S, I) else "no 'stop and fix' anywhere")
need("T2.5 timing + shape: start of next reply, before new content/question; 1-2 sentences each; active voice", CAD,
     r"(start|opens?|beginning)[^.]{0,60}(next )?reply|next reply[^.]{0,40}open|reply opens", r"before any new content|before any new|before new content",
     r"1.2 sentences", r"active voice", empty="no cadence bullet")
need("T2.6 scope: Phase 1 probes, quiz-checks, step 5 probes, spaced review", CAD,
     r"Phase 1", r"quiz-check", r"step 5", r"spaced", empty="no cadence bullet")
need("T2.7 visibility: visible reply text, never only thinking, md-log/Obsidian log", CAD,
     r"visible", r"thinking", r"md-?log|Obsidian log|\blog\b", empty="no cadence bullet")
STEP5 = []
on = False
for l in SL:
    if not on and re.match(r"\s*5\.\s.*explain it back", l, I): on = True; STEP5.append(l); continue
    if on and (heading_level(l) or re.match(r"[0-9]+\.\s", l)): break
    if on: STEP5.append(l)
STEP5 = flat("\n".join(STEP5))
need("T2.8 step 5 grading sentence references the cadence", STEP5, r"grad\w*.{0,200}cadence|cadence.{0,200}grad", empty="step 5 not found")
VOICE = flat("\n".join(section(SL, r"^## Voice mode")))
need("T2.9 voice mode: cadence as three short spoken sentences, no labels/bullets", VOICE,
     r"cadence", r"three", r"spoken|sentences", r"(label|bullet)")
check("T2.9b voice mode negates labels/bullets",
      "" if re.search(NEG + r"[^.]{0,80}(label|bullet)|(label|bullet)[^.]{0,80}" + NEG, VOICE, I) else "no negation near label/bullet in Voice mode")

cnt = len([l for l in SL if "AskUserQuestion" in l])
bs = base("skills/teach/SKILL.md").split("\n")
import difflib
d = list(difflib.ndiff(bs, SL))
added = [l[2:] for l in d if l.startswith("+ ")]; removed = [l[2:] for l in d if l.startswith("- ")]
bad_add = [l for l in added if "AskUserQuestion" in l and not re.search(NEG, l, I)]
check("T2.10a AskUserQuestion line count <= 18", "" if cnt <= 18 else "count=%d (base %d)" % (cnt, len([l for l in bs if "AskUserQuestion" in l])))
check("T2.10b added lines add no AskUserQuestion (unless negated)", "; ".join(l[:160] for l in bad_add))
KEEP = r"\[\[cite:|^#+ |spaced|interval|option"
EXEMPT = r"mini.explanation|Grade visibly|Establish|[Gg]rad(e|ing) each probe|[Gg]rad(e|ing)[^.]{0,40}visible"
rem = [l for l in removed if re.search(KEEP, l, I) and not re.search(EXEMPT, l, I)]
check("T2.11 removed lines do not touch cite syntax/headings/spaced/interval/option rules (review printed lines)", "; ".join(l[:160] for l in rem))

# ---------------------------------------------------------------- T3
CORE = "\n".join(l for l in section(PL, r"^## Core claims") if re.match(r"\s*- ", l))
DEFS = "\n".join(l for l in section(PL, r"^## Definitions") if re.match(r"\s*- ", l))
need("T3.1 Core claims template line says 'active' and 'causal'", CORE, r"active", r"causal", r"\[\[cite:", empty="no Core claims template line")
need("T3.2 Definitions template line keeps **<term>**, says 'active' and 'notation'", DEFS, r"\*\*<term>\*\*", r"active", r"notation", r"\[\[cite:", empty="no Definitions template line")

pi = next((i for i, l in enumerate(PL) if re.search(r"Paraphrase claims", l)), None)
PH = flat("\n".join(PL[max(0, pi - 20): pi + 25])) if pi is not None else ""
nopar = "no 'Paraphrase claims' line" if pi is None else ""
def p3(n, *pats): need(n, PH, *pats, empty=nopar)
p3("T3.3a Phrasing: actor is the subject, action an active verb", r"actor[^.]{0,80}subject|subject[^.]{0,80}actor", r"active verb|verb")
p3("T3.3b Phrasing: nominalizations turned into verbs", r"nominali[sz]ation", r"into (a )?verb|to (a )?verbs?|as verbs?|verbs")
p3("T3.3c Phrasing: before/after example", r"→|->|before.{0,300}after")
p3("T3.3d Phrasing: causal connector only when the span states or entails the link", r"because|\bso\b|which causes", r"only (when|if)", r"states|entails")
p3("T3.3e Phrasing: never copy a source sentence as the claim", r"(never|not|don.t)[^.]{0,30}cop(y|ies)[^.]{0,60}(sentence|claim|definition)")
p3("T3.3f Phrasing: exact source words only inside the citation anchor", r"only (inside|in|within)[^.]{0,40}(anchor|citation)|(inside|within) the (citation )?anchor[^.]{0,20}only")
p3("T3.3g Phrasing: keep every term, symbol and number", r"(every|all)[^.]{0,30}(term|symbol|number)|(term|symbol)[^.]{0,30}number", r"\bsymbol")
p3("T3.3h Phrasing: rephrasing never strengthens, generalizes or adds facts", r"rephras\w*[^.]{0,40}(never|not)[^.]{0,40}strengthen", r"generali[sz]e", r"\badd\b")

bp = base("hooks/source/librarian-prompt.md"); bpl = bp.split("\n")
Pn = flat(P)
cit = [l for l in section(bpl, r"^## Citations") if l.strip()]
mc = [l for l in cit if l not in PL]
check("T3.4 every non-blank line of base '## Citations' section is present verbatim", "; ".join(l[:100] for l in mc) if mc else ("" if cit else "base Citations section not found"))
bh = [l for l in bpl if l.startswith("## ")]; nh = [l for l in PL if l.startswith("## ")]
it = iter(nh); lost = [h for h in bh if h not in it]
check("T3.5 every base '## ' heading is still present, in the same order", ("lost or reordered: " + "; ".join(lost)) if lost else "")
bf = [s.strip() for s in re.split(r"(?<=[.!?])\s+", flat("\n".join(l for l in bpl if re.search(r"faithful|never (add|strengthen)|don.t strengthen", l, I)))) if re.search(r"faithful|strengthen", s, I)]
lostf = [s for s in bf if s not in Pn]
check("T3.6 base faithfulness sentence(s) still present verbatim (strengthening is OK only if the base sentence stays)",
      ("base sentence not found as a substring (strengthened/reworded? review): " + "; ".join(lostf)) if lostf else ("" if bf else "no base faithfulness sentence located"))
keep = [l for l in bpl if re.search(r"keep short ones verbatim|^## Quiz seeds|token", l, I)] + [l for l in section(bpl, r"^## The source is data") if l.strip()]
lk = [l for l in keep if l not in PL]
check("T3.7 base Examples 'keep short ones verbatim', Quiz seeds heading, token budget and injection-rule lines present verbatim", "; ".join(l[:100] for l in lk) if lk else ("" if keep else "nothing located in base"))
fixed = [l for l in section(bpl, r"^## Input") + [x for x in bpl if x.startswith("Source caveats name a span")] if l.strip()]
lf = [l for l in fixed if l not in PL]
check("T3.9 base '## Input' section and the Source caveats fixed-form line present verbatim", "; ".join(l[:100] for l in lf) if lf else "")
bs_ = base("hooks/source/librarian-prompt.md")
tmpl = [l for l in bpl if re.match(r"- <(figure label|worked example|question)|- Assumes:|- Earlier unit:|- \[(unclear|ocr-uncertain|injection-flagged)\]|- <a work|\d\. <question|- \$<LaTeX>", l)]
lt = [l for l in tmpl if l not in PL]
check("T3.10 untouched template lines (Key figures, Equations, Examples, Prerequisites, Quiz seeds, Further reading, caveats) unchanged", "; ".join(l[:100] for l in lt) if lt else ("" if tmpl else "nothing located"))

sys.exit(1 if NF else 0)
PY
