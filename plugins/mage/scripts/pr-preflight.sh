#!/usr/bin/env bash
# pr-preflight.sh - deterministic go/no-go before a pull request is prepared (no AI).
#
# Blocks when: gate evidence missing / stale (code changed after gates) / failing; code review, diff (spec-conformance)
# review or security review missing or with OPEN findings at a blocking severity; warns about files the spec did not plan; the spec changed after /mage:implement started (spec lock);
# acceptance criteria not covered by tests; slow gates or tests still deferred to /mage:verify; current branch is protected;
# testing/review phases are not done.
#
#   pr-preflight.sh [--base REF] [--json]     exit 0 = READY, 1 = BLOCKED

# shellcheck source=lib/common.sh
. "$(dirname "$0")/lib/common.sh"
mage_require_deps

BASE=""; AS_JSON=0
while [ $# -gt 0 ]; do case "$1" in --base) BASE="$2"; shift 2 ;; --json) AS_JSON=1; shift ;; *) shift ;; esac; done

PROJ="$(mage_project_dir)"
EFF="$(mage_eff "$PROJ")"
mage_scope_init "$EFF"
ADN="$(mage_audit_dir_name "$EFF")"
ADIR="$(mage_audit_dir "$PROJ" "$EFF")"
TICKET="$(mage_current_ticket "$PROJ" "$EFF")"
[ -z "$TICKET" ] && { echo "No active ticket ($ADN/current)." >&2; exit 1; }
TDIR="$ADIR/$TICKET"
BASE="$(mage_base_branch "$PROJ" "$EFF" "$BASE")"

FILES=()
while IFS= read -r f; do [ -n "$f" ] && FILES+=("$f"); done < <(mage_changed_files "$PROJ" "$BASE" "$ADN" "$(mage_spec_dir_name "$EFF")")
# risk and scope use changed + deleted files (deleting a high-risk file is a high-risk change)
FILES_JSON="$({ printf '%s\n' ${FILES[@]+"${FILES[@]}"}; mage_deleted_files "$PROJ" "$BASE" "$ADN" "$(mage_spec_dir_name "$EFF")"; } | jq -R . | jq -s -c 'map(select(length > 0)) | unique')"
LOCAL_JSON="$(mage_local_only_files "$PROJ" "$BASE" "$ADN" "$(mage_spec_dir_name "$EFF")" | jq -R . | jq -s -c 'map(select(length > 0))')"
FP="$(mage_diff_fingerprint "$PROJ" "$BASE" "$ADN" "$(mage_spec_dir_name "$EFF")")"

findings_json() { # file -> JSON array, or {"error": "..."}
  local f="$TDIR/$1"
  [ -f "$f" ] || { jq -n -c --arg m "$1 missing" '{error: $m}'; return; }
  mage_jq -c -R -s --arg n "$1" 'include "mage"; try (review_findings | if . == null then {error: "\($n) has no ```json review-findings block"} else . end) catch {error: "\($n): invalid findings JSON"}' "$f"
}
GATES="$( [ -f "$TDIR/gates.json" ] && cat "$TDIR/gates.json" || echo null)"
REVIEW="$(findings_json review.md)"
SECREV="$( [ -f "$TDIR/security-review.md" ] && findings_json security-review.md || echo null)"
DIFFREV="$(findings_json diff-review.md)"
SPEC="$(mage_spec_file "$PROJ" "$EFF" "$TICKET")"
META="$( [ -f "$SPEC" ] && mage_jq -R -s -c 'include "mage"; {stages: spec_stages}' "$SPEC" || echo '{}')"
PLAN_TXT="$(mage_plan_text "$SPEC")"
LOCK="$(mage_jq -n -c --argjson s "$(mage_ticket_state "$PROJ" "$EFF")" 'include "mage"; spec_lock_status($s)')"
ACPROB="$( [ -f "$SPEC" ] && mage_ac_coverage_problem "$PROJ" "$TDIR" "$SPEC" 1)"
BRANCH="$(git -C "$PROJ" rev-parse --abbrev-ref HEAD 2>/dev/null || echo "")"
HOST="$(mage_git_host "$PROJ")"; GH="$(mage_gh_state)"
SPEC_REL="$(mage_spec_dir_name "$EFF")/$TICKET.md"
SPEC_COMMIT=true; [ "$(mage_get "$EFF" spec.commit)" = "false" ] && SPEC_COMMIT=false
SPEC_DIRTY=""; git -C "$PROJ" ls-files --error-unmatch -- "$SPEC_REL" >/dev/null 2>&1 && SPEC_DIRTY=tracked

RESULT="$(mage_jq -n -c --arg t "$TICKET" --argjson eff "$EFF" --argjson files "$FILES_JSON" --arg fp "$FP" \
  --argjson g "$GATES" --argjson rev "$REVIEW" --argjson sec "$SECREV" --argjson drev "$DIFFREV" --argjson meta "$META" --rawfile spec_text "$( [ -f "$SPEC" ] && echo "$SPEC" || echo /dev/null)" --argjson lock "$LOCK" \
  --argjson local "$LOCAL_JSON" --arg gh "$GH" --arg host "$HOST" --argjson speccommit "$SPEC_COMMIT" --arg specdirty "$SPEC_DIRTY" --arg specrel "$SPEC_REL" --arg acprob "$ACPROB" --arg plan_txt "$PLAN_TXT" --arg br "$BRANCH" 'include "mage";
  ($eff.review.block_on_severity // ["critical","high"] | map(ascii_downcase)) as $block
  | ($eff.review.security_review // "always") as $secmode
  | classify_files($files; $eff) as $risk
  | {b: [], w: [], i: ["Diff risk: \($risk.risk) (\(($risk.reasons[0:4] | join("; ")) // "" | if . == "" then "no high-risk paths" else . end))"]}
  # 1. evidence
  | if $g == null then .b += ["No quality-gate evidence. Run run-gates.sh (/mage:test)."]
    else
      (if $g.diff_fingerprint != $fp then .b += ["Quality-gate evidence is STALE (code changed after gates ran). Re-run /mage:test."] else . end)
      # slow gates are deferred to /mage:verify (after review); the PR needs them executed
      | (if (($g.deferred // []) | length) > 0 then .b += ["Gates deferred to after review have not run: \($g.deferred | join(", ")). Run /mage:verify."] else . end)
      | (if ($g.overall | IN("PASS", "PASS_WITH_GAPS")) | not then
           .b += ["Quality gates not passing: \([$g.results[] | select(.status == "FAIL" or (.required and (.status | IN("PASS","WARN","DEFERRED") | not))) | .gate] | join(", "))"]
         else . end)
      | ([$g.results[] | select((.status | IN("SKIPPED","ERROR")) and (.summary | test("^no (changed|applicable)") | not)) | "\(.gate) (\(.status): \(.summary))"]) as $gaps
      | (if ($gaps | length) > 0 then .w += ["Gates NOT executed - must be stated in the PR: " + ($gaps | join("; "))] else . end)
    end
  # 2. findings
  | reduce ([["review.md", $rev], ["diff-review.md", $drev]] + (if $secmode == "always" or $sec != null then [["security-review.md", (if $sec == null then {error: "security-review.md missing"} else $sec end)]] else [] end))[] as [$name, $fs] (.;
      if ($fs | type) == "object" and $fs.error != null then .b += [$fs.error]
      else reduce $fs[] as $f (.;
        (($f.severity // "") | ascii_downcase) as $sev | (($f.status // "open") | ascii_downcase) as $st
        | if ($block | index([$sev])) and $st == "open" then .b += ["\($name): OPEN \($sev | ascii_upcase) finding \($f.id // "?"): \($f.title // "")"]
          elif ($block | index([$sev])) and $st == "accepted-risk" then
            .w += ["Accepted-risk \($sev) finding \($f.id // "?") REQUIRES explicit human reviewer sign-off in the PR: \($f.title // "") - \($f.justification // "no justification")"]
          else . end)
      end)
  # 2b. scope: changed files the spec did not plan (the diff-reviewer must have accounted for each)
  | [unplanned_files($files; $spec_text)[] | select(first_glob($eff.workflow.test_paths // []) == null)] as $unp   # new tests need not be planned file by file
  | (if ($unp | length) > 0 then .w += ["Files changed but not listed in the spec plan (check diff-review.md accounts for each): " + ($unp | join(", "))] else . end)
  # 2c. scope vs plan: the real diff must not exceed the risk the plan was assessed (and approved) at
  | (if $plan_txt != "" then scope_vs_plan($files; $plan_txt; $eff) as $sc | .b += $sc.blockers | .w += $sc.warnings else . end)
  # 3. the spec is unchanged since /mage:implement started (running that command is the approval)
  | (if ($lock.ok | not) then .b += [$lock.message] else .i += [$lock.message] end)
  # 3b. every acceptance criterion has a test
  | (if $acprob != "" then .b += ["Acceptance criteria not covered by tests: \($acprob). Run /mage:test (or /mage:verify for deferred tests)."] else . end)
  # 4. branch
  | (if $br != "" and (($eff.git.protected_branches // []) | any(. as $p | $br | glob_match($p))) then .b += ["Current branch \"\($br)\" is protected; create a feature branch."] else . end)
  | (if $br != "" and ($br | test("^(" + (($eff.git.branch_types // ["feature","bugfix"]) | join("|")) + ")/") | not) then .w += ["Branch \"\($br)\" does not follow \($eff.git.branch_pattern)"] else . end)
  # 5. mandatory phases
  | reduce ("testing", "review") as $ph (.;
      ($meta.stages[$ph].status // "pending") as $s
      | if $s != "done" then .b += ["Mandatory phase \"\($ph)\" is \($s) - run /mage:\(if $ph == "testing" then "test" else $ph end) first."] else . end)
  # 6. working-tree files that are not part of this change: never checked, never committed with it
  | (if ($local | length) > 0 then .i += ["Local files not part of this change (not checked; do not commit them with it): " + ($local[0:15] | join(", ")) + (if ($local | length) > 15 then " and \(($local | length) - 15) more" else "" end)] else . end)
  # 7. the spec file and the pull-request tool
  | (if $speccommit then .i += ["Spec: commit \($specrel) with the change (spec.commit)."]
     else .i += ["Spec: \($specrel) stays local (spec.commit = false); its content goes into the PR description."]
       | (if $specdirty == "tracked" then .w += ["spec.commit is false but \($specrel) is already tracked by git. Leave it out of the commits, or ask the tech lead."] else . end) end)
  | (if $host == "github" and $gh == "missing" then .i += ["GitHub CLI (gh) is not installed: a draft PR cannot be created from here. The title and description are printed for the developer to paste. Install: https://cli.github.com"]
     elif $host == "github" and $gh == "logged-out" then .i += ["GitHub CLI (gh) is installed but not logged in (gh auth login): the title and description are printed for the developer to paste."]
     elif $host != "github" then .i += ["Git host is \(if $host == "" then "unknown" else $host end): the PR title and description are printed for the developer to paste."]
     else . end)
  | {ticket: $t, ready: (.b | length == 0), blockers: .b, warnings: .w, info: .i, branch: $br, changed_files: $files, local_only: $local,
     pr_tool: {host: $host, gh: $gh}, spec_commit: $speccommit}')"

jq . <<<"$RESULT" >"$TDIR/preflight.json"
if [ "$AS_JSON" -eq 1 ]; then jq . <<<"$RESULT"
else
  jq -r '"PR preflight for \(.ticket): \(if .ready then "READY" else "BLOCKED" end)",
         (.blockers[] | "  BLOCKER: " + .), (.warnings[] | "  WARNING: " + .), (.info[] | "  info:    " + .)' <<<"$RESULT"
fi
[ "$(jq -r .ready <<<"$RESULT")" = "true" ]
