#!/usr/bin/env bash
# run-gates.sh - deterministic quality gates (no AI). Results are evidence, not claims.
#
# Gate statuses: PASS | FAIL | WARN (findings at warning level) | SKIPPED (not configured / not applicable)
#                | ERROR (configured but could not execute: tool missing, timeout)
#                | DEFERRED (a slow gate in a --tier fast run: it runs in /mage:verify, after review)
# Overall:  FAIL            a required gate is not PASS/WARN, or ANY gate FAILed
#           PASS_WITH_GAPS  executed gates pass but some configured gates did not run - must be disclosed in the PR
#           PASS            everything configured ran and passed
#
#   run-gates.sh [--base REF] [--only g1,g2] [--include integration,api_rest,api_graphql,di_compile,frontend]
#                [--tier fast|full] [--no-evidence] [--no-cache] [--full-unit] [--no-prefix] [--ticket KEY] [--json]
# Writes (active ticket): .ai-workflow/<T>/gates.json, test-results.md, logs/<gate>.log
#
# Tiers:  --tier fast  (/mage:implement check, /mage:test) runs the static gates, unit tests and the build; the gates in
#         quality_gates.slow_gates (integration, API, browser by default) are recorded as DEFERRED.
#         --tier full  (default; /mage:verify) runs everything.
# Scope:  a test gate runs the tests of this change (changed modules' Test/<Type> directories, changed browser specs),
#         not the whole suite; full suites belong to CI. quality_gates.scope.<gate> = "full" restores the whole suite.
#         Put {tests} in an integration/API/browser command to say where the selected tests go.
# Cache:  a gate that passed is not run again while its inputs (the command, the production files of the change and that
#         gate's own test files) are unchanged; the result is reported as reused, with the time of the real run.
# Time:   every result carries its seconds; quality_gates.budgets.<gate> overrides a gate's time limit.

# shellcheck source=lib/common.sh
. "$(dirname "$0")/lib/common.sh"
mage_require_deps

BASE=""; ONLY=""; INCLUDE=""; FULL_UNIT=0; NO_PREFIX=0; TICKET=""; AS_JSON=0; TIER=full; EVIDENCE=1; USE_CACHE=1
while [ $# -gt 0 ]; do
  case "$1" in
    --base) BASE="$2"; shift 2 ;; --only) ONLY="$2"; shift 2 ;; --include) INCLUDE="$2"; shift 2 ;;
    --full-unit) FULL_UNIT=1; shift ;; --no-prefix) NO_PREFIX=1; shift ;; --ticket) TICKET="$2"; shift 2 ;;
    --json) AS_JSON=1; shift ;; --tier) TIER="$2"; shift 2 ;; --no-evidence) EVIDENCE=0; shift ;; --no-cache) USE_CACHE=0; shift ;;
    *) shift ;;
  esac
done
case "$TIER" in fast|full) ;; *) echo "run-gates.sh: --tier must be fast or full" >&2; exit 2 ;; esac
# a failing browser run must end, not serve its HTML report and wait for a key press
export PLAYWRIGHT_HTML_OPEN="${PLAYWRIGHT_HTML_OPEN:-never}"

PROJ="$(mage_project_dir)"
EFF="$(mage_eff "$PROJ")"
mage_scope_init "$EFF"
ADN="$(mage_audit_dir_name "$EFF")"
ADIR="$(mage_audit_dir "$PROJ" "$EFF")"
if [ -n "$TICKET" ]; then export MAGE_SCOPE_TICKET="$TICKET"; else TICKET="$(mage_current_ticket "$PROJ" "$EFF")"; fi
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
# every changed and deleted file, one per line: the input list for the per-gate cache keys
jq -r '.[]' <<<"$FILES_JSON" >"$WORK/allfiles"; jq -r '.[]' <<<"$DELETED_JSON" >>"$WORK/allfiles"
# with an active ticket: results are cached per gate and long commands write a live log into the ticket's logs/
CACHE=""; CACHE_DIR=""; LIVE_DIR=""
if [ -n "$TICKET" ]; then
  CACHE_DIR="$ADIR/$TICKET/gate-cache"; LIVE_DIR="$ADIR/$TICKET/logs"
  mkdir -p "$CACHE_DIR" "$LIVE_DIR"
  CACHE="$CACHE_DIR/index.json"; [ -s "$CACHE" ] && jq -e 'type == "object"' "$CACHE" >/dev/null 2>&1 || echo '{}' >"$CACHE"
fi
# which gates this change makes required/recommended (company + project triggers), and the full required set
TRIG="$(mage_jq -n -c --argjson f "$(jq -n -c --argjson a "$FILES_JSON" --argjson d "$DELETED_JSON" '$a + $d | unique')" --argjson eff "$EFF" \
  'include "mage"; triggered_gates($f; $eff)')"
REQSET="$(mage_jq -n -c --argjson eff "$EFF" --argjson t "$TRIG" 'include "mage";
  [((.quality_gates.required? // []) + ($eff.quality_gates.required // []))[] | gate_key] + [$t[] | select(.level == "required") | .gate] | unique')"

# ---------------------------------------------------------------- helpers
G_T0=""; G_CACHED_AT=""
record() { # gate status summary required log
  local secs=0
  [ -n "$G_T0" ] && secs=$(( $(date +%s) - G_T0 ))
  printf '%s' "$5" >"$WORK/logs/$(echo "$1" | tr ':/' '__').log"
  jq -n -c --arg g "$1" --arg s "$2" --arg m "$3" --argjson r "$4" --argjson secs "$secs" --arg at "$G_CACHED_AT" \
    '{gate: $g, status: $s, summary: $m, required: $r, seconds: $secs} + (if $at != "" then {cached: true, ran_at: $at} else {} end)' >>"$RES"
}
is_required() { mage_jq -e -n --arg g "$1" --argjson r "$REQSET" 'include "mage"; $r | index([$g | gate_key]) != null' >/dev/null && echo true || echo false; }
budget() { # gate default_seconds -> the time limit for this gate (quality_gates.budgets.<gate> overrides the default)
  jq -r --arg g "$1" --argjson d "$2" '(.quality_gates.budgets[$g] // $d) | if type == "number" and . > 0 then floor else $d end' <<<"$EFF"
}
is_slow() { jq -e --arg g "$1" '(.quality_gates.slow_gates // ["integration", "api_rest", "api_graphql", "frontend"]) | index([$g]) != null' <<<"$EFF" >/dev/null; }

wrap() { # cmd -> command line (adds exec prefix for PHP tooling; Xdebug off unless the command sets XDEBUG_MODE itself)
  local c="$1" php=0
  case "$c" in php\ *|vendor/bin/*|bin/magento*|cd\ dev/tests*) php=1 ;; esac
  [ $php -eq 1 ] && c="export XDEBUG_MODE=off; $c"
  if [ $NO_PREFIX -eq 1 ] || [ -z "$PREFIX" ] || [ $php -eq 0 ]; then echo "$c"; return; fi
  echo "$PREFIX sh -c $(printf '%q' "$c")"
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
# The command's output goes to a file while it runs (.ai-workflow/<T>/logs/<gate>.live.log), so a long gate can be watched
# and a killed run leaves its output behind. The time limit also holds without timeout/gtimeout (see mage_timeout).
CUR_GATE=""
run_sh() { # timeout_seconds cmdline -> sets RC, OUT, SECS
  local t0 live="$WORK/live.out"; t0="$(date +%s)"
  [ -n "$LIVE_DIR" ] && [ -n "$CUR_GATE" ] && live="$LIVE_DIR/$(echo "$CUR_GATE" | tr ':/' '__').live.log"
  mage_timeout "$1" bash -c "$2" >"$live" 2>&1; RC=$?; [ $RC -eq 124 ] && RC=timeout
  OUT="$(cat "$live" 2>/dev/null)"; rm -f "${live:?}"
  SECS=$(( $(date +%s) - t0 ))
}

# ---------------------------------------------------------------- change-based test selection
# which kind of test a changed file is ("" = production code or anything else)
BROWSER_DIR="$(jq -r '.testing.browser.test_dir // empty' <<<"$EFF" | sed 's#^\./##; s#/*$##')"
ftype() {
  case "$1" in */node_modules/*) echo ""; return ;; esac
  if [ -n "$BROWSER_DIR" ]; then case "$1" in "$BROWSER_DIR"/*) echo browser; return ;; esac; fi
  case "$1" in
    */Test/Unit/*|dev/tests/unit/*) echo unit ;;
    */Test/Integration/*|dev/tests/integration/*) echo integration ;;
    */Test/Api/*|dev/tests/api-functional/*) echo api ;;
    *.spec.ts|*.spec.js|*.cy.ts|*.cy.js|e2e/*|*/e2e/*|playwright/*|cypress/*) echo browser ;;
    *) echo "" ;;
  esac
}
gate_type() { case "$1" in unit) echo unit ;; integration) echo integration ;; api_rest|api_graphql) echo api ;; frontend) echo browser ;; *) echo "" ;; esac; }
# module roots of the changed files: the nearest parent directory with a registration.php (works for app/code/Vendor/Module,
# a vendor-level custom path, a packages/ directory or a theme)
MODS=(); MODS_DONE=0
module_roots() {
  [ $MODS_DONE -eq 1 ] && return; MODS_DONE=1
  local f d m seen
  for f in ${FILES[@]+"${FILES[@]}"}; do
    case "$f" in vendor/*|generated/*) continue ;; esac
    d="$(dirname "$f")"
    while [ "$d" != "." ] && [ "$d" != "/" ]; do
      if [ -f "$d/registration.php" ]; then
        seen=0; for m in ${MODS[@]+"${MODS[@]}"}; do [ "$m" = "$d" ] && seen=1; done
        [ $seen -eq 0 ] && MODS+=("$d")
        break
      fi
      d="$(dirname "$d")"
    done
  done
}
# select_tests <type> -> SEL (project-relative paths): the tests that belong to this change
SEL=()
select_tests() {
  local type="$1" sub f m
  SEL=()
  case "$type" in unit) sub=Test/Unit ;; integration) sub=Test/Integration ;; api) sub=Test/Api ;; *) sub="" ;; esac
  if [ -n "$sub" ]; then
    module_roots
    for m in ${MODS[@]+"${MODS[@]}"}; do [ -d "$m/$sub" ] && SEL+=("$m/$sub"); done
    for f in ${FILES[@]+"${FILES[@]}"}; do
      case "$f" in */Test/Unit/*|*/Test/Integration/*|*/Test/Api/*) continue ;; esac   # already covered by its module directory
      [ "$(ftype "$f")" = "$type" ] || continue
      case "$f" in *Test.php) SEL+=("$f") ;; esac
    done
  else
    for f in ${FILES[@]+"${FILES[@]}"}; do
      [ "$(ftype "$f")" = browser ] || continue
      case "$f" in *.spec.ts|*.spec.js|*.cy.ts|*.cy.js) SEL+=("$f") ;; esac
    done
  fi
}
scope_of() { # gate -> change | full
  if [ "$1" = unit ] && [ $FULL_UNIT -eq 1 ]; then echo full; return; fi
  jq -r --arg g "$1" '.quality_gates.scope[$g] // "change" | if . == "full" then "full" else "change" end' <<<"$EFF"
}
# The selected paths are project-relative. A command that starts with "cd <dir> &&" runs somewhere else, so each path is
# rewritten for that directory: a test inside <dir> loses the "<dir>/" prefix ("cd tests/e2e && npx playwright test {tests}"
# gets "checkout.spec.ts"); a test outside it gets "../" per level ("cd dev/tests/integration && ..." gets
# "../../../app/code/Acme/Loyalty/Test/Integration").
cd_dir() { # cmd -> the directory of a leading "cd <dir> &&" (relative ones only), else nothing
  local d; d="$(printf '%s' "$1" | sed -n 's#^cd  *\([^ ;&]*\) *&&.*#\1#p')"
  case "$d" in ""|/*) return ;; esac
  d="${d#./}"; printf '%s' "${d%/}"
}
rel_to() { # project-relative-path cd-dir -> the path as seen from cd-dir
  [ -z "$2" ] && { printf '%s' "$1"; return; }
  case "$1" in "$2"/*) printf '%s' "${1#"$2"/}"; return ;; esac
  printf '%s%s' "$(printf '%s' "$2" | awk -F/ '{ for (i = 1; i <= NF; i++) printf "../" }')" "$1"
}

# ---------------------------------------------------------------- per-gate result cache
# key = gate + its command/settings + the content of its inputs. Inputs: the production files of the change, plus only
# this gate's own kind of test file (a browser-test edit does not invalidate di_compile or the unit gate). Static gates and
# custom gates depend on every changed file. Only PASS/WARN is reused; --no-cache runs everything.
gate_inputs_fp() { # gate
  local want all=0 f t list=()
  want="$(gate_type "$1")"
  case "$1" in di_compile) want="-" ;; unit|integration|api_rest|api_graphql|frontend) ;; *) all=1 ;; esac
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    if [ $all -eq 0 ]; then t="$(ftype "$f")"; [ -z "$t" ] || [ "$t" = "$want" ] || continue; fi
    list+=("$f")
  done <"$WORK/allfiles"
  mage_fingerprint "$PROJ" ${list[@]+"${list[@]}"}
}
cache_key() { # gate signature
  printf '%s|%s|%s|%s|%s|%s' "$1" "$2" "$PREFIX" "$NO_PREFIX" "$(scope_of "$1")" "$(gate_inputs_fp "$1")" | mage_sha256
}
G_REQ=""   # set by the custom-gate loop: a custom gate's "required" comes from its own definition
cached() { # gate signature fn args... - reuse a passed result with unchanged inputs, else run fn and remember a pass
  local gate="$1" sig="$2" key hit n0 last st old req; shift 2
  if [ -z "$CACHE" ]; then "$@"; return; fi
  key="$(cache_key "$gate" "$sig")"
  hit="$(jq -c --arg k "$key" '.[$k] // empty' "$CACHE" 2>/dev/null)"
  if [ -n "$hit" ] && [ $USE_CACHE -eq 1 ]; then
    req="$G_REQ"; [ -z "$req" ] && req="$(is_required "$gate")"
    G_CACHED_AT="$(jq -r .at <<<"$hit")"
    record "$gate" "$(jq -r .status <<<"$hit")" "$(jq -r .summary <<<"$hit") [reused: inputs unchanged since the run at $G_CACHED_AT]" \
      "$req" "$(cat "$CACHE_DIR/$key.log" 2>/dev/null)"
    G_CACHED_AT=""; return
  fi
  n0="$(grep -c . "$RES" || true)"
  "$@"
  [ "$(grep -c . "$RES" || true)" -gt "$n0" ] || return 0
  last="$(tail -1 "$RES")"; st="$(jq -r .status <<<"$last")"
  [ "$(jq -r .gate <<<"$last")" = "$gate" ] || return 0
  case "$st" in PASS|WARN) ;; *) return 0 ;; esac
  # keep one entry per gate: drop older ones and their logs
  for old in $(jq -r --arg g "$gate" 'to_entries[] | select(.value.gate == $g) | .key' "$CACHE" 2>/dev/null); do
    rm -f "${CACHE_DIR:?}/${old:?}.log"
  done
  cp "$WORK/logs/$(echo "$gate" | tr ':/' '__').log" "$CACHE_DIR/$key.log" 2>/dev/null
  jq -c --arg k "$key" --arg g "$gate" --arg at "$(mage_now)" --argjson r "$last" \
    'with_entries(select(.value.gate != $g)) + {($k): {gate: $g, status: $r.status, summary: $r.summary, seconds: $r.seconds, at: $at}}' \
    "$CACHE" >"$CACHE.tmp" 2>/dev/null && mv "$CACHE.tmp" "$CACHE"
}
cmd_sig() { jq -c --arg k "$1" '[.testing.commands[$k] // null, .quality_gates.new_violations_only // null]' <<<"$EFF"; }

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

# a test gate (unit, integration, API, browser): runs the tests that belong to this change, or the whole suite when
# quality_gates.scope.<gate> is "full". {tests} in the command marks where the selected tests go; the unit command
# gets them appended (its historical behaviour). Without {tests}, the other commands run as configured.
test_gate() { # gate timeout
  local gate="$1" to="$2" cmd type scope targets="" up p full last note="" req st has_ph
  req="$(is_required "$gate")"
  cmd="$(jq -r --arg k "$gate" '.testing.commands[$k] // empty' <<<"$EFF")"
  if [ -z "$cmd" ]; then record "$gate" SKIPPED "no testing.commands.$gate configured" "$req" ""; return; fi
  type="$(gate_type "$gate")"; scope="$(scope_of "$gate")"
  case "$cmd" in *"{tests}"*) has_ph=1 ;; *) has_ph=0 ;; esac
  if [ "$scope" = change ] && { [ $has_ph -eq 1 ] || [ "$gate" = unit ]; }; then
    select_tests "$type"
    if [ ${#SEL[@]} -eq 0 ]; then
      if [ "$req" = true ]; then record "$gate" SKIPPED "required, but this change has no $type tests to run (add tests for the changed code)" "$req" ""
      else record "$gate" SKIPPED "no applicable changed files (this change has no $type tests)" "$req" ""; fi
      return
    fi
    up="$(cd_dir "$cmd")"
    for p in "${SEL[@]}"; do targets="$targets $(printf '%q' "$(rel_to "$p" "$up")")"; done
    if [ $has_ph -eq 1 ]; then cmd="${cmd//\{tests\}/${targets# }}"; else cmd="$cmd$targets"; fi
    note="; ${#SEL[@]} test path(s) of this change"
  else
    cmd="${cmd//\{tests\}/}"
    if [ "$scope" = full ]; then note="; whole suite (scope: full)"
    elif [ "$gate" != unit ]; then note="; whole suite (put {tests} in testing.commands.$gate to run only this change's tests)"; fi
  fi
  if ! tool_ok "$cmd"; then record "$gate" ERROR "tool for \`${cmd%% *}\` not available (run composer install?)" "$req" ""; return; fi
  full="$(wrap "$cmd")"
  run_sh "$to" "$full"
  last="$(printf '%s\n' "$OUT" | grep -v '^[[:space:]]*$' | tail -1 | cut -c1-140)"
  if [ "$RC" = timeout ]; then record "$gate" ERROR "timeout after ${to}s$note" "$req" "\$ $full
$OUT"; return; fi
  if [ "$RC" -eq 0 ]; then st=PASS; else st=FAIL; fi
  record "$gate" "$st" "exit $RC in ${SECS}s; $last$note" "$req" "\$ $full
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
  local to; to="$(budget "$gate" 900)"
  if [ "$(mage_get "$EFF" quality_gates.new_violations_only)" = "false" ] || [ -z "$cmd" ]; then cmd_gate "$gate" "$key" "$3" 1 "$to"; return; fi
  for f in ${FILES[@]+"${FILES[@]}"}; do
    case "$f" in vendor/*|generated/*) continue ;; esac
    printf '%s' "$f" | grep -Eq "$3" && targets="$targets $(printf '%q' "$f")"
  done
  [ -z "$targets" ] && { record "$gate" SKIPPED "no applicable changed files" "$(is_required "$gate")" ""; return; }
  cmd="$cmd $4$targets"
  if ! tool_ok "$cmd"; then record "$gate" ERROR "tool for \`${cmd%% *}\` not available (run composer install?)" "$(is_required "$gate")" ""; return; fi
  full="$(wrap "$cmd")"; run_sh "$to" "$full"
  if [ "$RC" = timeout ]; then record "$gate" ERROR "timeout after ${to}s" "$(is_required "$gate")" "\$ $full
$OUT"; return; fi
  printf '%s' "$OUT" | sed -n '/^{/,$p' >"$WORK/$gate.report.json"
  if ! split="$(mage_jq -n -c --slurpfile r "$WORK/$gate.report.json" --slurpfile a "$WORK/added.json" --slurpfile f "$WORK/files.json" \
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

run_gate() {
  CUR_GATE="$1"; G_T0="$(date +%s)"
  if [ "$TIER" = fast ] && is_slow "$1"; then
    record "$1" DEFERRED "slow gate: runs in /mage:verify, after review" "$(is_required "$1")" ""; return
  fi
  case "$1" in
    php_lint) gate_php_lint ;;
    xml_wellformed) gate_xml ;;
    secret_scan) gate_secret_scan ;;
    forbidden_patterns) gate_forbidden ;;
    phpcs|phpcs_magento2) cached phpcs "$(cmd_sig phpcs)" gate_static phpcs phpcs '\.(php|phtml)$' --report=json ;;
    phpstan) cached phpstan "$(cmd_sig phpstan)" gate_static phpstan phpstan '^app/code/.*\.php$' '--error-format=json --no-progress' ;;
    unit) cached unit "$(cmd_sig unit)" test_gate unit "$(budget unit 1800)" ;;
    integration|api_rest|api_graphql) cached "$1" "$(cmd_sig "$1")" test_gate "$1" "$(budget "$1" 3600)" ;;
    frontend) cached frontend "$(cmd_sig frontend)" test_gate frontend "$(budget frontend 1800)" ;;
    di_compile) cached di_compile "$(cmd_sig di_compile)" cmd_gate di_compile di_compile "" 0 "$(budget di_compile 1800)" ;;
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

custom_gate() { # uses NAME CMD REQ SPEC
  local full
  full="$(wrap "$CMD")"; run_sh "$(jq -r '.timeout // 900' <<<"$SPEC")" "$full"
  if [ "$RC" = timeout ]; then record "$NAME" ERROR "timeout" "$REQ" "\$ $full
$OUT"
  elif [ "$RC" -eq 0 ]; then record "$NAME" PASS "exit 0 in ${SECS}s" "$REQ" "\$ $full
$OUT"
  else record "$NAME" FAIL "exit $RC in ${SECS}s" "$REQ" "\$ $full
$OUT"; fi
}
# custom project gates (skipped when --only is used, unless "custom" is listed)
if [ -z "$ONLY" ] || printf '%s' ",$ONLY," | grep -q ',custom,'; then
  N="$(jq '(.quality_gates.custom // []) | length' <<<"$EFF")"
  i=0
  while [ "$i" -lt "$N" ]; do
    SPEC="$(jq -c --argjson i "$i" '.quality_gates.custom[$i]' <<<"$EFF")"
    NAME="custom:$(jq -r '.name' <<<"$SPEC")"; CMD="$(jq -r '.command // empty' <<<"$SPEC")"; REQ="$(jq -r '.required // false' <<<"$SPEC")"
    CUR_GATE="$NAME"; G_T0="$(date +%s)"; G_REQ="$REQ"
    if [ -z "$CMD" ]; then record "$NAME" SKIPPED "custom gate without command" "$REQ" ""
    elif [ "$TIER" = fast ] && [ "$(jq -r '.tier // "fast"' <<<"$SPEC")" = slow ]; then
      record "$NAME" DEFERRED "slow gate: runs in /mage:verify, after review" "$REQ" ""
    else cached "$NAME" "$SPEC" custom_gate; fi
    G_REQ=""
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
  --arg fp "$(mage_diff_fingerprint "$PROJ" "$BASE" "$ADN" "$(mage_spec_dir_name "$EFF")")" --argjson eff "$EFF" --arg tier "$TIER" \
  --argjson local "$(mage_local_only_files "$PROJ" "$BASE" "$ADN" "$(mage_spec_dir_name "$EFF")" | jq -R . | jq -s -c 'map(select(length > 0))')" '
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
  | ([$r[] | select(.required and (.status != "PASS" and .status != "WARN" and .status != "DEFERRED")
                    and ((.status == "SKIPPED" and (.summary | test("^no (changed|applicable)"))) | not))] | length) as $freq
  | ([$r[] | select(.status == "FAIL")] | length) as $fail
  | ([$r[] | select(.status == "ERROR" or (.status == "SKIPPED" and (.summary | test("^no (changed|applicable)") | not)))] | length) as $gaps
  | {generated_at: $now, commit: $commit, base: $base, diff_ref: $ref, changed_files: $files, deleted_files: $deleted, local_only: $local, triggered: $trig, diff_fingerprint: $fp,
     tier: $tier, deferred: [$r[] | select(.status == "DEFERRED") | .gate], seconds: ([$r[] | .seconds // 0] | add // 0),
     overall: (if $freq > 0 or $fail > 0 then "FAIL" elif $gaps > 0 then "PASS_WITH_GAPS" else "PASS" end), results: $r}' "$RES")"

if [ -n "$TICKET" ] && [ $EVIDENCE -eq 1 ]; then
  TDIR="$ADIR/$TICKET"; mkdir -p "$TDIR/logs"
  for l in "$WORK"/logs/*.log; do [ -s "$l" ] && cp "$l" "$TDIR/logs/"; done
  jq . <<<"$REPORT" >"$TDIR/gates.json"
  jq -r --arg t "$TICKET" '
    "# Quality gate results - \($t)", "",
    "_Generated by run-gates.sh at \(.generated_at) on commit \(.commit) (diff vs \(.base) @ \(.diff_ref[0:12])). These results come from executed commands; raw output is in logs/._", "",
    "**Overall: \(.overall)**\(if .tier == "fast" then " (fast tier: static gates, unit tests and build; run before review)" else "" end)", "",
    "| Gate | Required | Status | Seconds | Summary |", "|---|---|---|---|---|",
    (.results[] | "| \(.gate) | \(if .required then "yes" else "no" end) | \(.status) | \(if .cached then "reused" else (.seconds // 0 | tostring) end) | \(.summary | gsub("\\|"; "/")) |"),
    (if (.deferred | length) > 0 then "", "Deferred to /mage:verify (slow gates run once, after review; NOT executed yet): \(.deferred | join(", "))" else empty end),
    (if (.triggered | length) > 0 then "", "Gates this change triggered (company/project rules):", "", (.triggered[] | "- \(.gate) - \(.level): \(.why) (\(.files | join(", ")))") else empty end),
    ([.results[] | select(.waived != null)] | if length > 0 then "", "Waived (could not run; disclosed, not passed):", "", (.[] | "- \(.gate): \(.waived.reason) - approved by \(.waived.approved_by), expires \(.waived.expires)") else empty end),
    "", "Changed files (\(.changed_files | length)):", "", (.changed_files[] | "- `\(.)`"),
    (if (.deleted_files | length) > 0 then "", "Deleted files (\(.deleted_files | length)):", "", (.deleted_files[] | "- `\(.)`") else empty end),
    (if ((.local_only // []) | length) > 0 then "", "Local files not part of this change (\(.local_only | length); not checked, not blocking, not for the commit):", "", (.local_only[0:30][] | "- `\(.)`"),
      (if (.local_only | length) > 30 then "- ... and \((.local_only | length) - 30) more" else empty end),
      "", "To include one in the change: stage it (`git add <file>`) or add it to the plan with /mage:spec." else empty end)' <<<"$REPORT" >"$TDIR/test-results.md"
fi

if [ $AS_JSON -eq 1 ]; then jq . <<<"$REPORT"
else
  jq -r '"Quality gates: \(.overall)  (\(.tier) tier, commit \(.commit), \(.changed_files | length) changed file(s), \(.seconds)s)",
         (.results[] | "  \(.status + "        " | .[0:8]) \(if .required then "*" else " " end) \(.gate + "                    " | .[0:20]) \(.summary)"),
         "  (* = required)",
         (if (.deferred | length) > 0 then "  Deferred to /mage:verify (after review): \(.deferred | join(", "))" else empty end),
         (if ((.local_only // []) | length) > 0 then "  info: \(.local_only | length) local file(s) are not part of this change and were not checked: \(.local_only[0:8] | join(", "))\(if (.local_only | length) > 8 then ", ..." else "" end)" else empty end)' <<<"$REPORT"
  [ -n "$TICKET" ] && [ $EVIDENCE -eq 1 ] && echo "Evidence: $ADN/$TICKET/test-results.md, gates.json, logs/"
fi
[ "$(jq -r .overall <<<"$REPORT")" = "FAIL" ] && exit 1
exit 0
