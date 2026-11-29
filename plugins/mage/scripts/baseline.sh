#!/usr/bin/env bash
# baseline.sh - technical-debt baseline for phpcs / phpstan (no AI).
#
# Existing projects rarely pass the Magento coding standard or static analysis everywhere. The gates already block only
# NEW violations (lines a change adds); this script records the debt that exists so it can be tracked, not hidden.
#
#   baseline.sh capture [--paths p1,p2]   run the tools over the custom code and write .claude/mage-baseline.json
#   baseline.sh report  [--json]          run them again and compare with the baseline (debt up / down, per file)
#
# Paths default to code.custom_module_paths. Commit .claude/mage-baseline.json with the onboarding change so the
# baseline is reviewed like any other config. A tool that is not installed or not configured is listed under
# "unavailable"; it is never counted as zero debt.

# shellcheck source=lib/common.sh
. "$(dirname "$0")/lib/common.sh"
mage_require_deps

MODE="${1:-}"; shift || true
PATHS=""; AS_JSON=0
while [ $# -gt 0 ]; do case "$1" in --paths) PATHS="$2"; shift 2 ;; --json) AS_JSON=1; shift ;; *) shift ;; esac; done
case "$MODE" in capture|report) ;; *) echo "usage: baseline.sh capture [--paths a,b] | report [--json]" >&2; exit 1 ;; esac

PROJ="$(mage_project_dir)"
EFF="$(mage_eff "$PROJ")"
PREFIX="$(mage_get "$EFF" runtime.exec_prefix)"
OUTF="$PROJ/.claude/mage-baseline.json"
cd "$PROJ" || exit 1
[ -z "$PATHS" ] && PATHS="$(jq -r '(.code.custom_module_paths // ["app/code"]) | join(",")' <<<"$EFF")"
TARGETS=""
for p in $(echo "$PATHS" | tr ',' ' '); do [ -e "$p" ] && TARGETS="$TARGETS $(printf '%q' "$p")"; done

measure() { # key json-flag -> JSON summary on stdout, or {"unavailable": reason}
  local cmd out
  cmd="$(jq -r --arg k "$1" '.testing.commands[$k] // empty' <<<"$EFF")"
  [ -z "$cmd" ] && { jq -n -c --arg k "$1" '{unavailable: "no testing.commands.\($k) configured"}'; return; }
  [ -z "$TARGETS" ] && { jq -n -c '{unavailable: "none of the baseline paths exist"}'; return; }
  case "${cmd%% *}" in vendor/bin/*) [ -e "${cmd%% *}" ] || [ -n "$PREFIX" ] || { jq -n -c --arg c "${cmd%% *}" '{unavailable: "\($c) not installed (composer install?)"}'; return; } ;; esac
  cmd="$cmd $2$TARGETS"
  if [ -n "$PREFIX" ]; then out="$(eval "$PREFIX sh -c $(printf '%q' "$cmd")" 2>/dev/null)"
  else out="$(bash -c "$cmd" 2>/dev/null)"; fi
  local js; js="$(printf '%s' "$out" | sed -n '/^{/,$p')"
  [ -z "$js" ] && { jq -n -c --arg c "${cmd%% *}" '{unavailable: "\($c) produced no JSON report (not installed in the runtime?)"}'; return; }
  printf '%s' "$js" | jq -c '
    [ (.files // {}) | to_entries[]
      | (.key | if contains("/app/") then "app/" + (split("/app/")[1:] | join("/app/")) else . end) as $f
      | .value.messages[]? | {f: $f, s: (.source // .identifier // "unknown")} ]
    | {total: length, by_file: (group_by(.f) | map({key: .[0].f, value: length}) | from_entries),
       by_rule: (group_by(.s) | map({key: .[0].s, value: length}) | sort_by(-.value) | .[0:20] | from_entries)}' 2>/dev/null \
    || jq -n -c '{unavailable: "tool ran but returned no JSON report"}'
}

# per-file summaries grow with the project: pass them to jq as files, never as arguments (argument size limit)
BW="$(mktemp -d 2>/dev/null || mktemp -d -t mage)"; trap 'rm -rf "$BW"' EXIT
measure phpcs --report=json >"$BW/cs.json"; measure phpstan '--error-format=json --no-progress' >"$BW/st.json"
NOW_J="$(jq -n -c --slurpfile cs "$BW/cs.json" --slurpfile st "$BW/st.json" \
  --arg at "$(mage_now)" --arg c "$(git rev-parse --short HEAD 2>/dev/null || echo none)" --arg p "$PATHS" \
  '{captured_at: $at, commit: $c, paths: ($p | split(",")), tools: {phpcs: $cs[0], phpstan: $st[0]}}')" || { echo "baseline.sh: could not build the report" >&2; exit 1; }
printf '%s' "$NOW_J" >"$BW/now.json"

if [ "$MODE" = capture ]; then
  mkdir -p "$PROJ/.claude"; jq . <<<"$NOW_J" >"$OUTF"
  jq -r '"Baseline written to .claude/mage-baseline.json (commit \(.commit)):",
    (.tools | to_entries[] | "  \(.key): \(if .value.unavailable then "unavailable - " + .value.unavailable else "\(.value.total) existing violation(s) in \(.value.by_file | length) file(s)" end)")' <<<"$NOW_J"
  echo "Commit it with the onboarding change. Gates block only violations in lines a change adds; this file tracks the rest."
  exit 0
fi

[ -f "$OUTF" ] || { echo "No baseline yet: run baseline.sh capture (normally during /mage:onboard)." >&2; exit 1; }
CMP="$(jq -c --slurpfile nowf "$BW/now.json" '$nowf[0] as $now | . as $b | {baseline_at: $b.captured_at, baseline_commit: $b.commit, now_commit: $now.commit,
  tools: ($now.tools | to_entries | map(.key as $k | .value as $n | ($b.tools[$k] // {}) as $o
    | {key: $k, value: (if $n.unavailable or $o.unavailable then {unavailable: ($n.unavailable // ("not in baseline: " + ($o.unavailable // "?")))}
        else {baseline: $o.total, now: $n.total, delta: ($n.total - $o.total),
              worse: [$n.by_file | to_entries[] | select(.value > ($o.by_file[.key] // 0)) | "\(.key) (\($o.by_file[.key] // 0) -> \(.value))"],
              better: [$o.by_file | to_entries[] | select(.value > ($n.by_file[.key] // 0)) | "\(.key) (\(.value) -> \($n.by_file[.key] // 0))"]} end)})
    | from_entries)}' "$OUTF")"
if [ $AS_JSON -eq 1 ]; then jq . <<<"$CMP"; exit 0; fi
jq -r '"Technical debt vs baseline (\(.baseline_commit) -> \(.now_commit)):",
  (.tools | to_entries[] | if .value.unavailable then "  \(.key): unavailable - \(.value.unavailable)"
     else "  \(.key): \(.value.baseline) -> \(.value.now) (\(if .value.delta > 0 then "+" else "" end)\(.value.delta))",
          (.value.worse[] | "    worse:  " + .), (.value.better[] | "    better: " + .) end)' <<<"$CMP"
