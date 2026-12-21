#!/bin/bash
# T1 (issue #8): static checks on skills/teach/SKILL.md step 5 "Explain it back".
# Prints "ok <name>" / "FAIL <name> :: <detail>" lines (tests/run.sh tallies them). Standalone: bash tests/test_explain_back_docs.sh
# SKILL_FILE=<path> checks a scratch copy instead (used to prove each check fails when its sentence is deleted).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
F="${SKILL_FILE:-$ROOT/skills/teach/SKILL.md}"
NF=0
ok()  { echo "ok $1"; }
bad() { echo "FAIL $1 :: $2"; NF=$((NF+1)); }

# Step-5 section: from the unindented numbered line holding "Explain it back" to the next numbered step / heading.
STEP=$(awk '
  !on && /^[[:space:]]*5\.[[:space:]].*[Ee]xplain it back/ { on=1; print; next }
  on && (/^#+ / || /^[0-9]+\.[[:space:]]/) { exit }
  on { print }' "$F" | tr '\n' ' ')
SRC=$(awk '/^## Source mode/{on=1;next} on&&/^## /{exit} on' "$F" | tr '\n' ' ')
VOICE=$(awk '/^## Voice mode/{on=1;next} on&&/^## /{exit} on' "$F" | tr '\n' ' ')
ALL=$(tr '\n' ' ' < "$F")

# need <name> <text> <pattern>...  every pattern (ERE, case-insensitive) must match <text>
need() {
  local n="$1" t="$2" p miss=""; shift 2
  [ -n "$STEP" ] || { bad "$n" "no step-5 'Explain it back' section found in $F"; return; }
  for p in "$@"; do printf '%s' "$t" | grep -Eiq -- "$p" || miss="$miss [$p]"; done
  [ -z "$miss" ] && ok "$n" || bad "$n" "missing pattern(s):$miss"
}
NEG='(never|not|no|without|n.t)'

# T1.1 position: numbered 5, after Phase 3 heading and step 4 Quiz-check, before the next Phase/## heading
P3=$(grep -nE '^#+ .*Phase 3' "$F" | head -1 | cut -d: -f1)
S4=$(grep -nE '^[[:space:]]*4\.[[:space:]].*[Qq]uiz-check' "$F" | head -1 | cut -d: -f1)
S5=$(grep -nE '^[[:space:]]*5\.[[:space:]].*[Ee]xplain it back' "$F" | head -1 | cut -d: -f1)
NX=$(awk -v s="${P3:-0}" 'NR>s && /^#+ /{print NR; exit}' "$F")
if [ -n "$P3" ] && [ -n "$S4" ] && [ -n "$S5" ] && [ "$S5" -gt "$S4" ] && [ "$S4" -gt "$P3" ] && { [ -z "$NX" ] || [ "$S5" -lt "$NX" ]; }; then ok "T1.1 step 5 'Explain it back' follows step 4 inside Phase 3"
else bad "T1.1 step 5 'Explain it back' follows step 4 inside Phase 3" "phase3=$P3 step4=$S4 step5=$S5 nextheading=$NX"; fi

# T1.2 loop sequence everywhere
SEQ=$(grep -n 'connect → quiz-check' "$F")
BADSEQ=$(grep -nE 'connect → quiz-check($|[^ ]| [^→])' "$F")
[ -n "$SEQ" ] && [ -z "$BADSEQ" ] && ok "T1.2a no loop sequence stops at quiz-check" || bad "T1.2a no loop sequence stops at quiz-check" "${BADSEQ:-no 'connect → quiz-check' line at all}"
NOEB=$(printf '%s\n' "$SEQ" | grep -vi 'quiz-check → explain it back')
[ -n "$SEQ" ] && [ -z "$NOEB" ] && ok "T1.2b every sequence line ends quiz-check → explain it back" || bad "T1.2b every sequence line ends quiz-check → explain it back" "${NOEB:-none}"
grep -qi 'motivate → establish → connect → quiz-check → explain it back' "$F" && ok "T1.2c full five-step sequence present" || bad "T1.2c full five-step sequence present" "missing"

need "T1.3 free text, never multiple choice / AskUserQuestion" "$STEP" 'free.?text|open.?ended|in (his|her|their) own words|types? (the|his|her|their) (answer|explanation)' \
  "$NEG[^.]{0,50}multiple.?choice|multiple.?choice[^.]{0,30}$NEG" "$NEG[^.]{0,60}AskUserQuestion|AskUserQuestion[^.]{0,40}$NEG" 'plain( reply)? text|ends? the turn'
need "T1.4 prompt shape" "$STEP" 'Explain to me' 'follows from' 'parent|depend' "(without|$NEG)[^.]{0,60}(giv|reveal|hint|leak)[^.]{0,40}(away|answer|explanation)"
need "T1.5 gaps vs key claims and dependency edges" "$STEP" 'key claims?' 'edges?|parent' 'compare|against|check'
need "T1.6 names the gap kinds" "$STEP" 'missing step|missing a step|skipped (a )?step' 'missing[^.]{0,6}why' 'causal direction|direction of cause|causal' 'undefined|without (a )?definition|not defined|never defined|term' 'vague' 'wrong'
need "T1.7 probe before re-teaching" "$STEP" 'probe|follow.?up' 'before[^.]{0,30}re.?teach|re.?teach[^.]{0,30}(after|only)' 'Socratic' 'multiple.?choice|MCQ' 'A/B/C/D|A, B, C|lettered' \
  "$NEG[^.]{0,60}AskUserQuestion|AskUserQuestion[^.]{0,40}$NEG" 'grad(e|ing)[^.]{0,60}visible|visible[^.]{0,40}grad(e|ing)' 'no re.?teach(ing)?[^.]{0,30}before|before[^.]{0,20}(the )?probe'
need "T1.8 fix branch: re-teach only that piece / acknowledge when known" "$STEP" 're.?teach[^.]{0,80}(only|just)|(only|just)[^.]{0,60}(that|the) (piece|part|gap)' 're.?check|check[^.]{0,30}again|verify' 'acknowledge[ ,.]' 'knew|already (knew|know)|known'
need "T1.9 advance only when no gaps remain" "$STEP" 'next node' 'no gaps?[^.]{0,20}(remain|left)|until[^.]{0,40}gaps?|only (when|once|after)' 'complete[^.]{0,80}no gaps?|no gaps?[^.]{0,40}complete'
need "T1.10 runs for every teachable node; lists content-free; short/easy not a reason" "$STEP" 'every node|each node|all nodes' 'teachable' 'title page' 'preface' 'acknowledg' 'table of contents' 'front|back matter' \
  "(short|easy)[^.]{0,80}$NEG[^.]{0,40}(reason|skip)|(not|never)[^.]{0,30}(reason|excuse)[^.]{0,30}skip"
need "T1.11 save gaps: node, description, retaught/known; visible summary outside source mode" "$STEP" 'retaught' 'known' 'node' 'descri|what (was )?(missing|wrong)' 'gap summary|summary of[^.]{0,20}gaps|summar' 'source mode'

need "T1.12a source mode: gaps checked against Core claims and Definitions, cites on correction" "$STEP $SRC" 'gaps?[^.]{0,120}Core claims|Core claims[^.]{0,120}gaps?' 'gaps?[^.]{0,120}Definitions|Definitions[^.]{0,120}gaps?' '(gap|re.?teach|correct)[^.]{0,120}\[\[cite:|\[\[cite:[^.]{0,120}(gap|re.?teach|correct)'
grep -qF 'source-brief.sh" gap' "$F" && ok "T1.12b Source mode command list has the gap command" || bad "T1.12b Source mode command list has the gap command" 'no source-brief.sh" gap line'
GAPLINE=$(printf '%s' "$SRC" | grep -Eio 'source-brief.sh" gap' | head -1)
[ -n "$GAPLINE" ] && ok "T1.12c gap command is inside the Source mode section" || bad "T1.12c gap command is inside the Source mode section" "not in section"
need "T1.12d --continue review order: gaps first, re-taught before known, then quiz seeds" "$SRC" '(--continue|continue)' 'gaps?[^.]{0,60}first|first[^.]{0,30}gaps?' 're.?taught[^.]{0,60}before[^.]{0,20}known' 'quiz seeds?'

need "T1.13 voice mode: step 5 short/speakable, one gap per turn, end on the question" "$STEP $VOICE" 'explain( it)? back[^.]{0,120}(short|spoken|speakable)|(voice|speak-on)[^.]{0,120}(short|speakable|one gap)' 'one gap' 'end(s|ing)? (on|with)[^.]{0,40}question|last (thing|sentence)[^.]{0,30}question'
[ -n "$VOICE" ] && printf '%s' "$VOICE" | grep -Eiq 'explain( it)? back|gaps?' && ok "T1.13b Voice mode section mentions explain-it-back/gaps" || bad "T1.13b Voice mode section mentions explain-it-back/gaps" "no mention in Voice mode section"
need "T1.14 logging: everything visible, not only in thinking" "$STEP" 'visible' 'md-?log|log' 'thinking' 'explanation' 'probes?' 'grad' 'gaps?'

# T1.15 regression: steps 1-4 still present in order before step 5; voice section intact
ord=$(awk '/^[[:space:]]*1\.[[:space:]].*Motivate/{a=NR} /^[[:space:]]*2\.[[:space:]].*Establish/{b=NR} /^[[:space:]]*3\.[[:space:]].*Connect/{c=NR} /^[[:space:]]*4\.[[:space:]].*Quiz-check/{d=NR} /^[[:space:]]*5\.[[:space:]].*[Ee]xplain it back/{e=NR} END{print (a&&b&&c&&d&&e&&a<b&&b<c&&c<d&&d<e)?1:0}' "$F")
[ "$ord" = 1 ] && ok "T1.15a steps 1-4 present in order before step 5" || bad "T1.15a steps 1-4 present in order before step 5" "order check failed"
grep -q '^## Voice mode' "$F" && grep -q 'Check question last' "$F" && ok "T1.15b voice section intact" || bad "T1.15b voice section intact" "missing"
exit $((NF>0))
