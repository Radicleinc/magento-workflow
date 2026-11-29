#!/usr/bin/env bash
# run-gates.sh - deterministic quality gates (no AI). Results are evidence, not claims.
#
# Gate statuses: PASS | FAIL | WARN (findings at warning level) | SKIPPED (not configured / not applicable)
#                | ERROR (configured but could not execute: tool missing, timeout)
# Overall:  FAIL            a required gate is not PASS/WARN, or ANY gate FAILed
#           PASS_WITH_GAPS  executed gates pass but some configured gates did not run - must be disclosed in the PR
#           PASS            everything configured ran and passed
#
#   run-gates.sh [--base REF] [--only g1,g2] [--include integration,api_rest,api_graphql,di_compile,frontend]
#                [--full-unit] [--no-prefix] [--ticket KEY] [--json]
# Writes (active ticket): .ai-workflow/<T>/gates.json, test-results.md, logs/<gate>.log

# shellcheck source=lib/common.sh
. "$(dirname "$0")/lib/common.sh"
mage_require_deps

BASE=""; ONLY=""; INCLUDE=""; FULL_UNIT=0; NO_PREFIX=0; TICKET=""; AS_JSON=0
while [ $# -gt 0 ]; do
  case "$1" in
    --base) BASE="$2"; shift 2 ;; --only) ONLY="$2"; shift 2 ;; --include) INCLUDE="$2"; shift 2 ;;
    --full-unit) FULL_UNIT=1; shift ;; --no-prefix) NO_PREFIX=1; shift ;; --ticket) TICKET="$2"; shift 2 ;;
    --json) AS_JSON=1; shift ;; *) shift ;;
  esac
done

PROJ="$(mage_project_dir)"
EFF="$(mage_eff "$PROJ")"
ADN="$(mage_audit_dir_name "$EFF")"
ADIR="$(mage_audit_dir "$PROJ" "$EFF")"
[ -z "$TICKET" ] && TICKET="$(mage_current_ticket "$PROJ" "$EFF")"
BASE="$(mage_base_branch "$PROJ" "$EFF" "$BASE")"
PREFIX="$(mage_get "$EFF" runtime.exec_prefix)"
cd "$PROJ" || exit 1

FILES=()
while IFS= read -r f; do [ -n "$f" ] && FILES+=("$f"); done < <(mage_changed_files "$PROJ" "$BASE" "$ADN" "$(mage_spec_dir_name "$EFF")")
REF="$MAGE_REF"
[ -z "$REF" ] && REF="$(git merge-base "$BASE" HEAD 2>/dev/null || echo HEAD)"

WORK="$(mktemp -d 2>/dev/null || mktemp -d -t mage)"
trap 'rm -rf "$WORK"' EXIT
RES="$WORK/results.jsonl"; : >"$RES"
mkdir -p "$WORK/logs"

# ---------------------------------------------------------------- added lines as JSON {file: [[n, text]...]}
TRACKED="$WORK/tracked"; git ls-files >"$TRACKED" 2>/dev/null
for f in ${FILES[@]+"${FILES[@]}"}; do
  if grep -qxF "$f" "$TRACKED"; then
    git diff -U0 "$REF" -- "$f" | awk -v f="$f" '
      /^@@/ { if (match($0, /\+[0-9]+/)) cur = substr($0, RSTART + 1, RLENGTH - 1) + 0; next }
      /^\+\+\+/ { next }
      /^\+/ { printf "%s\t%d\t%s\n", f, cur, substr($0, 2); cur++; next }
      /^-/ { next }
      { cur++ }'
  else
    awk -v f="$f" '{ printf "%s\t%d\t%s\n", f, NR, $0 }' "$f"
  fi
done >"$WORK/added.tsv"
ADDED="$(jq -R -s -c 'split("\n") | map(select(length > 0) | split("\t") | {f: .[0], n: (.[1] | tonumber), t: (.[2:] | join("\t"))})
  | reduce .[] as $x ({}; .[$x.f] += [[$x.n, $x.t]])' "$WORK/added.tsv")"
FILES_JSON="$(printf '%s\n' ${FILES[@]+"${FILES[@]}"} | jq -R . | jq -s -c 'map(select(length > 0))')"
# Large data goes to jq as files (--slurpfile), never as arguments: a big change exceeds the argument limit
# (128 KB per argument on Linux, 1 MB in total on macOS), and a failed jq must not look like "nothing found".
printf '%s' "$ADDED" >"$WORK/added.json"; printf '%s' "$FILES_JSON" >"$WORK/files.json"
DELETED_JSON="$(mage_deleted_files "$PROJ" "$BASE" "$ADN" "$(mage_spec_dir_name "$EFF")" | jq -R . | jq -s -c 'map(select(length > 0))')"
TODAY="$(date +%Y-%m-%d)"
# which gates this change makes required/recommended (company + project triggers), and the full required set
TRIG="$(mage_jq -n -c --argjson f "$(jq -n -c --argjson a "$FILES_JSON" --argjson d "$DELETED_JSON" '$a + $d | unique')" --argjson eff "$EFF" \
  'include "mage"; triggered_gates($f; $eff)')"
REQSET="$(mage_jq -n -c --argjson eff "$EFF" --argjson t "$TRIG" 'include "mage";
  [((.quality_gates.required? // []) + ($eff.quality_gates.required // []))[] | gate_key] + [$t[] | select(.level == "required") | .gate] | unique')"

# ---------------------------------------------------------------- helpers
record() { # gate status summary required log
  printf '%s' "$5" >"$WORK/logs/$(echo "$1" | tr ':/' '__').log"
  jq -n -c --arg g "$1" --arg s "$2" --arg m "$3" --argjson r "$4" '{gate: $g, status: $s, summary: $m, required: $r}' >>"$RES"
}
is_required() { mage_jq -e -n --arg g "$1" --argjson r "$REQSET" 'include "mage"; $r | index([$g | gate_key]) != null' >/dev/null && echo true || echo false; }
TIMEOUT_BIN=""; command -v timeout >/dev/null 2>&1 && TIMEOUT_BIN=timeout; [ -z "$TIMEOUT_BIN" ] && command -v gtimeout >/dev/null 2>&1 && TIMEOUT_BIN=gtimeout

wrap() { # cmd -> command line (adds exec prefix for PHP tooling)
  if [ $NO_PREFIX -eq 1 ] || [ -z "$PREFIX" ]; then echo "$1"; return; fi
  case "$1" in php\ *|vendor/bin/*|bin/magento*|cd\ dev/tests*) echo "$PREFIX sh -c $(printf '%q' "$1")" ;; *) echo "$1" ;; esac
}
tool_ok() { # cmd
  local first; first="${1%% *}"
  case "$first" in
    vendor/bin/*|bin/magento) [ -e "$PROJ/$first" ]; return ;;
    cd) return 0 ;;
  esac
  { [ -n "$PREFIX" ] && [ $NO_PREFIX -eq 0 ]; } && return 0
  command -v "$first" >/dev/null 2>&1
}
run_sh() { # timeout_seconds cmdline -> sets RC, OUT, SECS
  local t0; t0="$(date +%s)"
  if [ -n "$TIMEOUT_BIN" ]; then OUT="$($TIMEOUT_BIN "$1" bash -c "$2" 2>&1)"; RC=$?; [ $RC -eq 124 ] && RC=timeout
  else OUT="$(bash -c "$2" 2>&1)"; RC=$?; fi
  SECS=$(( $(date +%s) - t0 ))
}

cmd_gate() { # gate key filter_regex append(0|1) timeout
  local gate="$1" key="$2" filt="$3" append="$4" to="$5" cmd targets="" f full last
  cmd="$(jq -r --arg k "$key" '.testing.commands[$k] // empty' <<<"$EFF")"
  if [ -z "$cmd" ]; then record "$gate" SKIPPED "no testing.commands.$key configured" "$(is_required "$gate")" ""; return; fi
  if [ "$append" = 1 ]; then
    for f in ${FILES[@]+"${FILES[@]}"}; do
      case "$f" in vendor/*|generated/*) continue ;; esac
      printf '%s' "$f" | grep -Eq "$filt" && targets="$targets $(printf '%q' "$f")"
    done
    [ -z "$targets" ] && { record "$gate" SKIPPED "no applicable changed files" "$(is_required "$gate")" ""; return; }
    cmd="$cmd$targets"
  fi
  if ! tool_ok "$cmd"; then record "$gate" ERROR "tool for \`${cmd%% *}\` not available (run composer install?)" "$(is_required "$gate")" ""; return; fi
  full="$(wrap "$cmd")"
  run_sh "$to" "$full"
  last="$(printf '%s\n' "$OUT" | grep -v '^[[:space:]]*$' | tail -1 | cut -c1-140)"
  if [ "$RC" = timeout ]; then record "$gate" ERROR "timeout after ${to}s" "$(is_required "$gate")" "\$ $full
$OUT"; return; fi
  if [ "$RC" -eq 0 ]; then st=PASS; else st=FAIL; fi
  record "$gate" "$st" "exit $RC in ${SECS}s; $last" "$(is_required "$gate")" "\$ $full
(exit $RC, ${SECS}s)
$OUT"
}

# ---------------------------------------------------------------- gates
gate_php_lint() {
  local php=() f bad="" norun="" log="" rt=""
  for f in ${FILES[@]+"${FILES[@]}"}; do case "$f" in *.php|*.phtml) php+=("$f") ;; esac; done
  if [ ${#php[@]} -eq 0 ]; then record php_lint SKIPPED "no changed PHP files" "$(is_required php_lint)" ""; return; fi
  for f in "${php[@]}"; do
    mage_php_lint "$PROJ" "$EFF" "$f" "$NO_PREFIX"
    rt="$LINT_RUNTIME"
    case "$LINT_STATUS" in syntax) bad="$bad $f" ;; norun) norun="$norun $f" ;; esac
    log="$log\$ php -l $f   [$LINT_RUNTIME]
$LINT_OUT
"
  done
  if [ -n "$bad" ]; then record php_lint FAIL "syntax errors in:$bad ($rt)" "$(is_required php_lint)" "$log"
  elif [ -n "$norun" ]; then record php_lint ERROR "not run:$norun - $LINT_OUT" "$(is_required php_lint)" "$log"
  else record php_lint PASS "${#php[@]} file(s) OK ($rt)" "$(is_required php_lint)" "$log"; fi
}

gate_xml() {
  local xs=() f bad="" log=""
  for f in ${FILES[@]+"${FILES[@]}"}; do case "$f" in *.xml) xs+=("$f") ;; esac; done
  if [ ${#xs[@]} -eq 0 ]; then record xml_wellformed SKIPPED "no changed XML files" "$(is_required xml_wellformed)" ""; return; fi
  for f in "${xs[@]}"; do
    mage_xml_check "$PROJ" "$EFF" "$f"
    case "$XML_STATUS" in
      bad) bad="$bad$f: $XML_OUT
" ;;
      norun) record xml_wellformed ERROR "$XML_OUT" "$(is_required xml_wellformed)" ""; return ;;
    esac
  done
  if [ -n "$bad" ]; then record xml_wellformed FAIL "malformed XML" "$(is_required xml_wellformed)" "$bad"
  else record xml_wellformed PASS "${#xs[@]} file(s) well-formed" "$(is_required xml_wellformed)" "$log"; fi
}

gate_secret_scan() {
  local out n
  if ! out="$(mage_jq -n -r --slurpfile a "$WORK/added.json" --slurpfile f "$WORK/files.json" --argjson eff "$EFF" 'include "mage"; scan_secrets($a[0]; $f[0]; $eff)[]')"; then
    record secret_scan ERROR "secret scan could not run (jq failed); nothing was checked" "$(is_required secret_scan)" ""; return
  fi
  n="$(printf '%s' "$out" | grep -c . || true)"
  if [ "$n" -gt 0 ]; then record secret_scan FAIL "$n potential secret(s)" "$(is_required secret_scan)" "$out"
  else record secret_scan PASS "scanned $(jq 'length' <<<"$ADDED") file(s)" "$(is_required secret_scan)" ""; fi
}

gate_forbidden() {
  local r ne nw log
  if ! r="$(mage_jq -n -c --slurpfile a "$WORK/added.json" --argjson eff "$EFF" 'include "mage"; scan_forbidden($a[0]; $eff)')"; then
    record forbidden_patterns ERROR "forbidden-pattern scan could not run (jq failed); nothing was checked" "$(is_required forbidden_patterns)" ""; return
  fi
  ne="$(jq '.errors | length' <<<"$r")"; nw="$(jq '.warnings | length' <<<"$r")"
  log="$(jq -r '(.errors[] | "ERROR " + .), (.warnings[] | "WARN  " + .)' <<<"$r")"
  if [ "$ne" -gt 0 ]; then record forbidden_patterns FAIL "$ne error(s), $nw warning(s)" "$(is_required forbidden_patterns)" "$log"
  elif [ "$nw" -gt 0 ]; then record forbidden_patterns WARN "$nw warning(s)" "$(is_required forbidden_patterns)" "$log"
  else record forbidden_patterns PASS "scanned $(jq 'length' <<<"$ADDED") file(s)" "$(is_required forbidden_patterns)" ""; fi
}

# phpcs / phpstan: run on changed files with a JSON report and block only on violations in added lines
# (pre-existing violations in those files are reported as debt). Falls back to the exit code if no JSON comes back.
gate_static() { # gate key filter json_flag
  local gate="$1" key="$2" cmd targets="" f full split nn ne nexist
  cmd="$(jq -r --arg k "$key" '.testing.commands[$k] // empty' <<<"$EFF")"
  if [ "$(mage_get "$EFF" quality_gates.new_violations_only)" = "false" ] || [ -z "$cmd" ]; then cmd_gate "$gate" "$key" "$3" 1 900; return; fi
  for f in ${FILES[@]+"${FILES[@]}"}; do
    case "$f" in vendor/*|generated/*) continue ;; esac
    printf '%s' "$f" | grep -Eq "$3" && targets="$targets $(printf '%q' "$f")"
  done
  [ -z "$targets" ] && { record "$gate" SKIPPED "no applicable changed files" "$(is_required "$gate")" ""; return; }
  cmd="$cmd $4$targets"
  if ! tool_ok "$cmd"; then record "$gate" ERROR "tool for \`${cmd%% *}\` not available (run composer install?)" "$(is_required "$gate")" ""; return; fi
  full="$(wrap "$cmd")"; run_sh 900 "$full"
  if [ "$RC" = timeout ]; then record "$gate" ERROR "timeout after 900s" "$(is_required "$gate")" "\$ $full
$OUT"; return; fi
  printf '%s' "$OUT" | sed -n '/^{/,$p' >"$WORK/report.json"
  if ! split="$(mage_jq -n -c --slurpfile r "$WORK/report.json" --slurpfile a "$WORK/added.json" --slurpfile f "$WORK/files.json" \
                 'include "mage"; if ($r | length) == 0 then error("no JSON report") else split_violations($r[0]; $a[0]; $f[0]) end' 2>/dev/null)"; then
    if [ "$RC" -eq 0 ]; then record "$gate" PASS "exit 0 in ${SECS}s (no JSON report; whole files checked)" "$(is_required "$gate")" "\$ $full
$OUT"
    else record "$gate" FAIL "exit $RC in ${SECS}s (no JSON report, so new and existing violations could not be separated)" "$(is_required "$gate")" "\$ $full
$OUT"; fi
    return
  fi
  ne="$(jq '[.new[] | select(.type == "ERROR")] | length' <<<"$split")"; nn="$(jq '.new | length' <<<"$split")"
  nexist="$(jq '.existing | length' <<<"$split")"
  printf '%s' "$split" >"$WORK/$gate.violations.json"
  local log; log="\$ $full   (exit $RC, ${SECS}s)
$(jq -r '(.new[] | "NEW      \(.type) \(.file):\(.line) \(.message) [\(.source)]"), (.existing[] | "EXISTING \(.type) \(.file):\(.line) \(.message) [\(.source)]")' <<<"$split")"
  local debt=""; [ "$nexist" -gt 0 ] && debt="; $nexist pre-existing in changed files (debt, not blocking)"
  if [ "$ne" -gt 0 ]; then record "$gate" FAIL "$ne new error(s), $((nn - ne)) new warning(s)$debt" "$(is_required "$gate")" "$log"
  elif [ "$nn" -gt 0 ]; then record "$gate" WARN "$nn new warning(s)$debt" "$(is_required "$gate")" "$log"
  else record "$gate" PASS "no new violations$debt" "$(is_required "$gate")" "$log"; fi
}

gate_unit() {
  local base dirs="" f d
  base="$(jq -r '.testing.commands.unit // empty' <<<"$EFF")"
  if [ -n "$base" ] && [ $FULL_UNIT -eq 0 ]; then
    for f in ${FILES[@]+"${FILES[@]}"}; do
      d="$(printf '%s' "$f" | sed -n 's#^\(app/code/[^/]*/[^/]*\)/.*#\1#p')"
      [ -n "$d" ] && [ -d "$d/Test/Unit" ] && case " $dirs " in *" $d/Test/Unit "*) ;; *) dirs="$dirs $d/Test/Unit" ;; esac
    done
    if [ -n "$dirs" ]; then EFF="$(jq -c --arg c "$base$dirs" '.testing.commands.unit = $c' <<<"$EFF")"; fi
  fi
  cmd_gate unit unit "" 0 1800
}

run_gate() {
  case "$1" in
    php_lint) gate_php_lint ;;
    xml_wellformed) gate_xml ;;
    secret_scan) gate_secret_scan ;;
    forbidden_patterns) gate_forbidden ;;
    phpcs|phpcs_magento2) gate_static phpcs phpcs '\.(php|phtml)$' --report=json ;;
    phpstan) gate_static phpstan phpstan '^app/code/.*\.php$' '--error-format=json --no-progress' ;;
    unit) gate_unit ;;
    integration|api_rest|api_graphql) cmd_gate "$1" "$1" "" 0 3600 ;;
    di_compile|frontend) cmd_gate "$1" "$1" "" 0 1800 ;;
    *) record "$1" SKIPPED "unknown gate" "$(is_required "$1")" "" ;;
  esac
}

if [ -n "$ONLY" ]; then GATES="$(echo "$ONLY" | tr ',' ' ')"
else
  GATES="php_lint xml_wellformed secret_scan forbidden_patterns phpcs phpstan unit"
  for g in $(jq -r '.[]' <<<"$REQSET") $(jq -r '.[].gate' <<<"$TRIG") $(echo "$INCLUDE" | tr ',' ' '); do
    [ "$g" = phpcs_magento2 ] && g=phpcs
    case " $GATES " in *" $g "*) ;; *) GATES="$GATES $g" ;; esac
  done
fi
for g in $GATES; do run_gate "$g"; done

# custom project gates (skipped when --only is used, unless "custom" is listed)
if [ -z "$ONLY" ] || printf '%s' ",$ONLY," | grep -q ',custom,'; then
  N="$(jq '(.quality_gates.custom // []) | length' <<<"$EFF")"
  i=0
  while [ "$i" -lt "$N" ]; do
    SPEC="$(jq -c --argjson i "$i" '.quality_gates.custom[$i]' <<<"$EFF")"
    NAME="custom:$(jq -r '.name' <<<"$SPEC")"; CMD="$(jq -r '.command // empty' <<<"$SPEC")"; REQ="$(jq -r '.required // false' <<<"$SPEC")"
    if [ -z "$CMD" ]; then record "$NAME" SKIPPED "custom gate without command" "$REQ" ""
    else
      FULL="$(wrap "$CMD")"; run_sh "$(jq -r '.timeout // 900' <<<"$SPEC")" "$FULL"
      if [ "$RC" = timeout ]; then record "$NAME" ERROR "timeout" "$REQ" "\$ $FULL
$OUT"
      elif [ "$RC" -eq 0 ]; then record "$NAME" PASS "exit 0 in ${SECS}s" "$REQ" "\$ $FULL
$OUT"
      else record "$NAME" FAIL "exit $RC in ${SECS}s" "$REQ" "\$ $FULL
$OUT"; fi
    fi
    i=$((i + 1))
  done
fi

# a required gate that did not run at all (e.g. --only) is evidence missing, not a pass
for g in $(jq -r '.[]' <<<"$REQSET"); do
  [ "$g" = phpcs_magento2 ] && g=phpcs
  jq -e -s --arg g "$g" 'any(.[]; .gate == $g)' "$RES" >/dev/null || record "$g" SKIPPED "required but not run in this invocation (--only)" true ""
done
COMMIT="$(git rev-parse --short HEAD 2>/dev/null || echo '(no commits)')"
REPORT="$(mage_jq -s -c --argjson trig "$TRIG" --arg today "$TODAY" --arg now "$(mage_now)" --arg commit "$COMMIT" --arg base "$BASE" --arg ref "$REF" \
  --argjson files "$FILES_JSON" --argjson deleted "$(mage_deleted_files "$PROJ" "$BASE" "$ADN" "$(mage_spec_dir_name "$EFF")" | jq -R . | jq -s -c .)" \
  --arg fp "$(mage_diff_fingerprint "$PROJ" "$BASE" "$ADN" "$(mage_spec_dir_name "$EFF")")" --argjson eff "$EFF" '
  include "mage";
  map(. as $x | ($x.gate | gate_key) as $k
      | ([$trig[] | select(.gate == $k)] | first) as $t
      | active_waiver($k; $eff; $today) as $w
      | (if $t != null then .trigger = "\($t.level): \($t.why) (\($t.files | join(", ")))" else . end)
      | if $w == null then .
        elif .status == "FAIL" then .summary += " [waiver for \($k) ignored: a waiver never covers a FAIL]"
        elif (.status == "ERROR") or (.status == "SKIPPED" and (.summary | test("^no (changed|applicable)") | not)) then
          .required = false | .waived = $w | .summary += " [WAIVED until \($w.expires) by \($w.approved_by): \($w.reason)]"
        else . end) as $r
  | ([$r[] | select(.required and (.status != "PASS" and .status != "WARN")
                    and ((.status == "SKIPPED" and (.summary | test("^no (changed|applicable)"))) | not))] | length) as $freq
  | ([$r[] | select(.status == "FAIL")] | length) as $fail
  | ([$r[] | select(.status == "ERROR" or (.status == "SKIPPED" and (.summary | test("^no (changed|applicable)") | not)))] | length) as $gaps
  | {generated_at: $now, commit: $commit, base: $base, diff_ref: $ref, changed_files: $files, deleted_files: $deleted, triggered: $trig, diff_fingerprint: $fp,
     overall: (if $freq > 0 or $fail > 0 then "FAIL" elif $gaps > 0 then "PASS_WITH_GAPS" else "PASS" end), results: $r}' "$RES")"

if [ -n "$TICKET" ]; then
  TDIR="$ADIR/$TICKET"; mkdir -p "$TDIR/logs"
  for l in "$WORK"/logs/*.log; do [ -s "$l" ] && cp "$l" "$TDIR/logs/"; done
  jq . <<<"$REPORT" >"$TDIR/gates.json"
  jq -r --arg t "$TICKET" '
    "# Quality gate results - \($t)", "",
    "_Generated by run-gates.sh at \(.generated_at) on commit \(.commit) (diff vs \(.base) @ \(.diff_ref[0:12])). These results come from executed commands; raw output is in logs/._", "",
    "**Overall: \(.overall)**", "", "| Gate | Required | Status | Summary |", "|---|---|---|---|",
    (.results[] | "| \(.gate) | \(if .required then "yes" else "no" end) | \(.status) | \(.summary | gsub("\\|"; "/")) |"),
    (if (.triggered | length) > 0 then "", "Gates this change triggered (company/project rules):", "", (.triggered[] | "- \(.gate) - \(.level): \(.why) (\(.files | join(", ")))") else empty end),
    ([.results[] | select(.waived != null)] | if length > 0 then "", "Waived (could not run; disclosed, not passed):", "", (.[] | "- \(.gate): \(.waived.reason) - approved by \(.waived.approved_by), expires \(.waived.expires)") else empty end),
    "", "Changed files (\(.changed_files | length)):", "", (.changed_files[] | "- `\(.)`"),
    (if (.deleted_files | length) > 0 then "", "Deleted files (\(.deleted_files | length)):", "", (.deleted_files[] | "- `\(.)`") else empty end)' <<<"$REPORT" >"$TDIR/test-results.md"
fi

if [ $AS_JSON -eq 1 ]; then jq . <<<"$REPORT"
else
  jq -r '"Quality gates: \(.overall)  (commit \(.commit), \(.changed_files | length) changed file(s))",
         (.results[] | "  \(.status + "        " | .[0:8]) \(if .required then "*" else " " end) \(.gate + "                    " | .[0:20]) \(.summary)"),
         "  (* = required)"' <<<"$REPORT"
  [ -n "$TICKET" ] && echo "Evidence: $ADN/$TICKET/test-results.md, gates.json, logs/"
fi
[ "$(jq -r .overall <<<"$REPORT")" = "FAIL" ] && exit 1
exit 0
