#!/usr/bin/env bash
# shellcheck disable=SC1010  # "done" is a literal argument to ticket.sh stage, not a loop keyword
# End-to-end demonstration of the Magento AI workflow on the sample project, ticket ACME-142.
# Needs only bash, jq, git and php (for the lint/smoke gate).
#
# Legend in the output:
#   [DETERMINISTIC]  executed live by this script (workflow scripts, hooks, git, php)
#   [AI]             artifact authored by Claude acting as the named agent, following the phase skill;
#                    replayed from examples/demo/artifacts so the run is reproducible without API access
#   [HUMAN]          a human action (typing the next phase command); typing /mage:<phase> is simulated by feeding the
#                    UserPromptExpansion hook the event Claude Code sends, which writes the phase grant
#
# Usage: examples/demo/run_demo.sh [workdir]      (default workdir: /tmp/mage-demo)

REPO="$(cd "$(dirname "$0")/../.." && pwd)"
PLUGIN="$REPO/plugins/mage"
S="$PLUGIN/scripts"
ART="$REPO/examples/demo/artifacts"
WORK="${1:-/tmp/mage-demo}"
P="$WORK/acme-store"
T=ACME-142
export CLAUDE_PLUGIN_ROOT="$PLUGIN" CLAUDE_PROJECT_DIR="$P"
export GIT_AUTHOR_NAME="Dev" GIT_AUTHOR_EMAIL="dev@acme.test" GIT_COMMITTER_NAME="Dev" GIT_COMMITTER_EMAIL="dev@acme.test"

step() { printf '\n\n======================================================================\n%s\n======================================================================\n' "$*"; }
note() { printf '>> %s\n' "$*"; }
decision() { # mode payload-json -> ALLOW / DENY: reason / ASK: reason
  local out; out="$(printf '%s' "$2" | bash "$S/hooks.sh" "$1")"
  if [ -z "$out" ]; then echo "ALLOW"; else jq -r '.hookSpecificOutput | (.permissionDecision | ascii_upcase) + ": " + .permissionDecisionReason' <<<"$out"; fi
}
bash_payload() { jq -n -c --arg c "$1" '{tool_name: "Bash", tool_input: {command: $c}}'; }
file_payload() { jq -n -c --arg t "$1" --arg f "$2" '{tool_name: $t, tool_input: {file_path: $f}}'; }
copy_tree() { (cd "$1" && find . -type f | while IFS= read -r f; do mkdir -p "$P/$(dirname "$f")"; cp "$f" "$P/$f"; done); }
typed() { # /mage:<cmd> [args] - the developer types a phase command (Claude Code fires UserPromptExpansion)
  local name="${1#/}"; shift
  jq -n -c --arg n "$name" --arg a "$*" '{hook_event_name: "UserPromptExpansion", expansion_type: "slash_command", command_source: "plugin",
    command_name: $n, command_args: $a, prompt: "/\($n) \($a)", session_id: "demo"}' | bash "$S/hooks.sh" phase-grant
  note "[HUMAN] typed /$name $* -> phase grant: $(jq -c '{phase, ticket}' "$P/.ai-workflow/phase-grant.json" 2>/dev/null)"
}
phase() { # require <phase> - what the phase command does first
  note "[DETERMINISTIC] phase gate: ticket.sh require $1"
  bash "$S/ticket.sh" require "$1"
}

rm -rf "$WORK" && mkdir -p "$WORK"
cp -r "$REPO/examples/sample-project" "$P"
cd "$P" && git init -q -b main && git add -A && git commit -qm "chore: baseline" && note "Sample project at $P (git baseline committed)"

# --------------------------------------------------------------------------------------------- onboarding
step "ONBOARDING (/mage:onboard)"
mkdir -p .ai-workflow; typed /mage:onboard
note "[DETERMINISTIC] check-deps.sh"
bash "$S/check-deps.sh"
note "[DETERMINISTIC] discover-project.sh --draft-config (excerpt)"
bash "$S/discover-project.sh" --draft-config | jq '{platform, runtime, testing, ci, ticketing}'
note "[DETERMINISTIC] discover-project.sh --apply --yes (creates only missing workflow files; app code untouched)"
bash "$S/discover-project.sh" --apply --yes
note "[AI] onboarding refines the draft (business rules, review rules, custom smoke gate)"
cp "$ART/onboard/magento-workflow.json" .claude/magento-workflow.json
note "[HUMAN] tech lead records time-boxed waivers for tooling this project has not installed yet (phpcs, phpunit, DI compile)."
note "        Without them, any PHP change FAILs: the company triggers make those gates required. A waiver discloses the gap; it never passes a FAIL."
UNTIL="$(jq -n -r 'now + 30 * 86400 | strftime("%Y-%m-%d")')"
jq --arg u "$UNTIL" '.quality_gates.exceptions = [
    {gate: "phpcs_magento2", reason: "magento/magento-coding-standard not installed yet (MAINT-12)", approved_by: "lead@acme.test", expires: $u},
    {gate: "unit", reason: "phpunit not installed in this environment yet (MAINT-12)", approved_by: "lead@acme.test", expires: $u},
    {gate: "di_compile", reason: "no runtime for setup:di:compile on CI yet (MAINT-13)", approved_by: "lead@acme.test", expires: $u}]' \
  .claude/magento-workflow.json >"$WORK/cfg.json" && mv "$WORK/cfg.json" .claude/magento-workflow.json
jq -c '.quality_gates.exceptions[] | {gate, expires}' .claude/magento-workflow.json
note "[DETERMINISTIC] baseline.sh capture - records existing phpcs/phpstan debt (here: tools unavailable, listed as such, never as zero)"
bash "$S/baseline.sh" capture
note "[AI] browser testing (step 3b): no Playwright/Cypress found. Asked the developer: Playwright (recommended) / Cypress / not now."
note "[HUMAN] chooses 'not now' for the demo (no Node in this sandbox): recorded as testing.browser, storefront ACs get manual checks"
jq '.testing.browser = {framework: "none", base_url: null, decision: "declined (dev@acme.test): no Node runtime in the demo sandbox", declined_reason: "demo sandbox"}' \
  .claude/magento-workflow.json >"$WORK/cfg.json" && mv "$WORK/cfg.json" .claude/magento-workflow.json
note "[HUMAN] project lead adds a phase add-on: .claude/mage/phases/test.md (the README next to it came from --apply)"
cp "$ART/onboard/phases/test.md" .claude/mage/phases/test.md; sed 's/^/   /' .claude/mage/phases/test.md
note "[DETERMINISTIC] Claude editing it would need the developer's OK:"
decision pre-file "$(file_payload Edit "$P/.claude/mage/phases/test.md")"
note "[HUMAN] developer adds a local override (no Warden on this machine) -> .claude/magento-workflow.local.json (gitignored)"
cp "$ART/onboard/magento-workflow.local.json" .claude/magento-workflow.local.json
note "[DETERMINISTIC] mage-config.sh validate"
bash "$S/mage-config.sh" validate
git add -A && git commit -qm "chore: onboard Claude Code Magento workflow"
note "Onboarding committed: $(git show --stat --format= HEAD | tail -1); app code changed: $(git diff --name-only HEAD~1 -- app composer.json | grep -c . || true) file(s)"

step "SESSION START (what Claude sees: company rules + effective project config)"
echo '{"hook_event_name":"SessionStart","source":"startup"}' | bash "$S/hooks.sh" session-start | sed -n '/## Workflow/,$p'

# --------------------------------------------------------------------------------------------- phase 1
SPEC="specs/$T.md"
fill_spec() { # body text -> replaces the spec sections between the intro note and the Progress log
  BODY="$1" perl -0pi -e 's/^## 1\. Requirement\n.*?(?=^## Progress log)/$ENV{BODY}\n/sm' "$SPEC"
}
state() { sed -n '/<!-- mage:state:start/,/<!-- mage:state:end -->/p' "$SPEC" | grep -v '^<!--'; }

step "PHASE 1 - [HUMAN] types: /mage:spec $T <ticket text>"
git switch -q -c feature/ACME-142-vip-loyalty-multiplier && note "[DETERMINISTIC] feature branch created"
typed /mage:spec $T "VIP customers should earn more loyalty points ..."
bash "$S/ticket.sh" start $T --title "VIP customers earn more loyalty points" --source "manual (Jira not connected in demo)"
bash "$S/ticket.sh" stage spec in_progress
note "[AI] mage:magento-architect -> $SPEC sections 1-3. Question 1 (cap before or after the multiplier?) is blocking,"
note "     so the Technical plan is held back (section 4 keeps its not-written marker)"
BODY_FULL="$(cat "$ART/$T/spec-body.md")"
fill_spec "$(printf '%s' "$BODY_FULL" | perl -0pe 's/\| After: it is a liability limit, for all customers\. \| Finance \(Lena, via developer\), 2026-11-26 \|/| | |/; s/^## 4\. Technical plan\n.*/## 4. Technical plan\n<!-- mage:plan-not-written -->\n/sm')"
sed -n '/## 3. Decisions/,/^## 4/p' "$SPEC" | grep -E '^(## 3|\|)'
note "CHECKPOINT: Claude stops and asks the blocking question. The phase stays in_progress:"
state
note "[DETERMINISTIC] a normal prompt (\"go ahead and implement it\") cannot run a phase: no /mage:implement grant exists"
bash "$S/ticket.sh" require implementation; echo "(exit $?)"
decision pre-file "$(file_payload Edit "$P/app/code/Acme/Loyalty/Model/PointsCalculator.php")"
decision pre-bash "$(bash_payload "sed -i 's/return 0;/return 1;/' app/code/Acme/Loyalty/Model/PointsCalculator.php")"

step "SESSION LOST - what a new Claude session sees at start (SessionStart hook reads the spec)"
echo '{"hook_event_name":"SessionStart","source":"startup"}' | bash "$S/hooks.sh" session-start | sed -n '/## Active ticket/,$p'

step "PHASE 1, second pass - [HUMAN] types: /mage:spec $T cap applies after the multiplier (finance)"
typed /mage:spec $T "cap applies after the multiplier (finance)"
note "[AI] records the answer in section 3 and writes the Technical plan into section 4"
fill_spec "$BODY_FULL"
sed -n '/## 3. Decisions/,/^## 4/p' "$SPEC" | grep '^| 1 '
note "[DETERMINISTIC] classify-risk.sh plan (reads only the Technical plan section)"
bash "$S/classify-risk.sh" plan "$SPEC"
bash "$S/ticket.sh" stage spec done --note "risk=medium" || { echo "phase transition refused - demo stops"; exit 1; }
note "[HUMAN] OKs committing the spec, so the ticket can be resumed on any machine or by another developer"
git add "$SPEC" && git commit -qm "docs($T): spec" && git log --oneline -1
note "CHECKPOINT: Claude says: The spec is ready (specs/$T.md). Review it; if you approve it, run /mage:implement $T."
note "[DETERMINISTIC] no separate approval script. Claude cannot forge the grant or the spec lock:"
decision pre-file "$(file_payload Write "$P/.ai-workflow/phase-grant.json")"
decision pre-bash "$(bash_payload "echo '{}' > .ai-workflow/$T/spec-lock.json")"

# --------------------------------------------------------------------------------------------- phase 3
step "PHASE 2 - [HUMAN] types: /mage:implement $T   (running it is the approval of the spec)"
typed /mage:implement $T
phase implementation
bash "$S/ticket.sh" stage implementation in_progress
note "[DETERMINISTIC] spec locked:"; jq -c '{spec_sha256: .spec_sha256[0:12], locked_by, risk}' ".ai-workflow/$T/spec-lock.json"
note "[AI] mage:magento-developer implements plan steps 1-5 (artifacts/code-v1)"
copy_tree "$ART/$T/code-v1"
note "[AI] ticks steps 1-5 in the spec's Technical plan (ticking does not count as a spec change)"
perl -pi -e 's/^- \[ \] (\d)\./- [x] $1./' "$SPEC"; grep -c "^- \[x\]" "$SPEC" | sed "s/^/   steps ticked: /"
note "[DETERMINISTIC] PostToolUse checks on each edited file (php -l / XML well-formedness / ObjectManager) + audit:"
for f in $(git status --porcelain | awk '{print $2}' | grep -v '^.ai-workflow' | grep -E '\.(php|xml)$'); do
  printf '   %-60s ' "$f"; file_payload Edit "$P/$f" | bash "$S/hooks.sh" post-edit && echo OK
done
for f in $(git status --porcelain | awk '{print $2}' | grep -v '^.ai-workflow'); do
  jq -n -c --arg f "$P/$f" '{hook_event_name: "PostToolUse", session_id: "demo", agent_type: "mage:magento-developer", tool_name: "Edit", tool_input: {file_path: $f}}' | bash "$S/hooks.sh" audit
done
tail -1 .ai-workflow/audit.jsonl
note "di_compile: NOT RUN - bin/magento is a stub in the sample skeleton (reported honestly)"
bash "$S/ticket.sh" stage implementation done --note "5 files" || { echo "phase transition refused - demo stops"; exit 1; }
note "CHECKPOINT: Claude stops; developer reviews git diff. Next: /mage:test $T"

step "SPEC CHANGED AFTER IMPLEMENTATION STARTED - the flow stops"
note "[HUMAN] edits an acceptance criterion in $SPEC by hand, then types /mage:test $T"
cp "$SPEC" "$WORK/spec.bak"
perl -pi -e 's/^- AC6: All settings are store-scoped/- AC6: All settings are website-scoped/' "$SPEC"
typed /mage:test $T
phase testing; echo "(exit $?)"
note "[HUMAN] reverts the edit (the decision stays store scope). A real change would go through /mage:spec, then /mage:implement again."
cp "$WORK/spec.bak" "$SPEC"

# --------------------------------------------------------------------------------------------- phase 4
step "PHASE 3 - [HUMAN] types: /mage:test $T"
typed /mage:test $T
phase testing
bash "$S/ticket.sh" stage testing in_progress
note "[DETERMINISTIC] environment check before the test agent starts (a NOT READY result stops the phase; nothing is repaired):"
bash "$S/test-readiness.sh" --tier fast
note "[AI] mage:magento-test-engineer (mode fast) adds unit tests + extends the project smoke gate (artifacts/tests-v1)"
copy_tree "$ART/$T/tests-v1"
note "[AI] maps every acceptance criterion to a test (tests carry @ac tags) -> ac-coverage.json"
note "[DETERMINISTIC] before the coverage file exists, testing cannot be marked done:"
bash "$S/run-gates.sh" --tier fast >/dev/null
bash "$S/ticket.sh" stage testing done 2>&1 | head -1
cp "$ART/$T/ac-coverage-v1.json" ".ai-workflow/$T/ac-coverage.json"
jq -r '.criteria[] | "   \(.ac)  \(if (.tests | length) > 0 then (.tests | map(.name) | join(", ")) else "manual: " + .manual end)"' ".ai-workflow/$T/ac-coverage.json"
note "[DETERMINISTIC] run-gates.sh --tier fast (static gates, unit tests, build; slow gates would be DEFERRED to /mage:verify)"
bash "$S/run-gates.sh" --tier fast
note "[AI] project add-on step (.claude/mage/phases/test.md): custom smoke gate -> $(jq -r '.results[] | select(.gate == "custom:smoke-loyalty") | "\(.status): \(.summary)"' ".ai-workflow/$T/gates.json")"
bash "$S/ticket.sh" stage testing done --note "overall=PASS_WITH_GAPS (phpunit/phpcs waived, phpstan not installed)" || { echo "phase transition refused - demo stops"; exit 1; }
note "CHECKPOINT: Claude stops and shows the gate table verbatim, plus: add-on steps run: test.md (custom smoke gate result above). Next: /mage:review $T"

# --------------------------------------------------------------------------------------------- phase 5
step "PHASE 4 - [HUMAN] types: /mage:review $T"
typed /mage:review $T
phase review
bash "$S/ticket.sh" stage review in_progress
bash "$S/ticket.sh" capture-diff
echo "   unplanned files: $(grep -c . ".ai-workflow/$T/unplanned-files.txt" || true)"
note "[AI] mage:diff-reviewer, mage:magento-code-reviewer and mage:security-reviewer (read-only, in parallel)"
cp "$ART/$T/diff-review-v1.md" ".ai-workflow/$T/diff-review.md"
cp "$ART/$T/review-v1.md" ".ai-workflow/$T/review.md"; cp "$ART/$T/security-review-v1.md" ".ai-workflow/$T/security-review.md"
grep -h 'Verdict' ".ai-workflow/$T/diff-review.md" ".ai-workflow/$T/review.md" ".ai-workflow/$T/security-review.md"
sed -n '/^| AC |/,/^$/p' ".ai-workflow/$T/diff-review.md"
for f in diff-review.md review.md security-review.md; do
  jq -L "$S/lib" -R -s -r 'include "mage"; review_findings[] | "   \(.id + "      " | .[0:6]) \(.severity + "             " | .[0:13]) \(.status + "       " | .[0:7]) \(.title)"' ".ai-workflow/$T/$f"
done
bash "$S/ticket.sh" stage review done --note "DR: 2 high open; CR: 1 high, 2 medium open" || { echo "phase transition refused - demo stops"; exit 1; }
note "CHECKPOINT: Claude stops for triage. Developer chooses to fix DR-1/DR-2 (= CR-1/CR-3) and CR-2."
note "[DETERMINISTIC] if the developer tried /mage:pr now - pr-preflight.sh:"
bash "$S/pr-preflight.sh"; echo "(exit $?)"

step "FIX LOOP - [HUMAN] types: /mage:implement $T fix CR-1, CR-2  ->  /mage:test $T  ->  /mage:review $T"
typed /mage:implement $T fix CR-1, CR-2
phase implementation
bash "$S/ticket.sh" stage implementation in_progress
note "[DETERMINISTIC] re-opening implementation marks later phases stale:"
bash "$S/ticket.sh" status | sed -n '2,8p'
note "[AI] mage:magento-developer fixes CR-1/CR-2 (artifacts/code-v2)"
copy_tree "$ART/$T/code-v2"
bash "$S/ticket.sh" stage implementation done --note "fixed CR-1, CR-2" || { echo "phase transition refused - demo stops"; exit 1; }
note "[DETERMINISTIC] /mage:pr now would see stale evidence:"
bash "$S/pr-preflight.sh" | grep -E "STALE|Mandatory|BLOCKED"
typed /mage:test $T
phase testing
bash "$S/ticket.sh" stage testing in_progress
note "[AI] test engineer adds the missing VIP+cap cases (artifacts/tests-v2)"
copy_tree "$ART/$T/tests-v2"
cp "$ART/$T/ac-coverage-v2.json" ".ai-workflow/$T/ac-coverage.json"
note "[DETERMINISTIC] the new smoke case would have caught CR-1 - run it against the v1 code:"
cp app/code/Acme/Loyalty/Model/PointsCalculator.php "$WORK/pc_v2.php"
cp "$ART/$T/code-v1/app/code/Acme/Loyalty/Model/PointsCalculator.php" app/code/Acme/Loyalty/Model/PointsCalculator.php
php dev/tools/smoke-loyalty.php | grep -E "FAIL|failed"; cp "$WORK/pc_v2.php" app/code/Acme/Loyalty/Model/PointsCalculator.php
note "[DETERMINISTIC] run-gates.sh --tier fast on the fixed code (gates whose inputs did not change are reused)"
bash "$S/run-gates.sh" --tier fast
bash "$S/ticket.sh" stage testing done --note "overall=PASS_WITH_GAPS" || { echo "phase transition refused - demo stops"; exit 1; }
typed /mage:review $T
phase review
bash "$S/ticket.sh" stage review in_progress
bash "$S/ticket.sh" capture-diff
note "[AI] re-review (pass 2)"
cp "$ART/$T/diff-review-v2.md" ".ai-workflow/$T/diff-review.md"
cp "$ART/$T/review-v2.md" ".ai-workflow/$T/review.md"; cp "$ART/$T/security-review-v2.md" ".ai-workflow/$T/security-review.md"
grep -h 'Verdict' ".ai-workflow/$T/diff-review.md" ".ai-workflow/$T/review.md" ".ai-workflow/$T/security-review.md"
bash "$S/ticket.sh" stage review done --note "DR: 0 open blocking; CR: 0 open blocking; SEC: 0 open" || { echo "phase transition refused - demo stops"; exit 1; }

# --------------------------------------------------------------------------------------------- phase 5
step "PHASE 5 - /mage:verify $T is not needed for this ticket"
note "[DETERMINISTIC] this change triggered no slow gate (integration, API, browser) and no criterion was deferred, so ticket.sh marked verify as skipped:"
bash "$S/ticket.sh" status | grep -E "^  (verify|next)"

# --------------------------------------------------------------------------------------------- phase 6
step "PHASE 6 - [HUMAN] types: /mage:pr $T"
typed /mage:pr $T
note "[DETERMINISTIC] pr-preflight.sh - the PR phase stops here unless it is READY"
if ! bash "$S/pr-preflight.sh"; then echo "PR preflight BLOCKED - the demo stops, as /mage:pr would."; exit 1; fi
bash "$S/ticket.sh" stage pr in_progress
note "[AI] writes the QA handoff (summary for testing + Gherkin scenarios) and the Pending follow-ups into the spec, sections 5-6"
QA="$(cat "$ART/$T/spec-qa.md")" perl -0pi -e 's/^## 5\. Pending\n.*?(?=^## Progress log)/$ENV{QA}\n\n/sm' "$SPEC"
sed -n '/^### Summary of changes for testing/,/^### Suggested/p' "$SPEC" | head -6
note "[DETERMINISTIC] the spec lock still holds (sections 5-6 are outside the locked part of the spec):"
bash "$S/ticket.sh" status | grep "spec:"
note "[AI] proposes commits; [HUMAN] OKs. A --no-verify attempt would be:"
decision pre-bash "$(bash_payload 'git commit --no-verify -m x')"
note "[AI] pr.md from the company template; test table spliced VERBATIM from test-results.md"
TD=".ai-workflow/$T"
TABLE="$(grep '^|' "$TD/test-results.md")"
META="$(grep '^_Generated' "$TD/test-results.md")"
GAPS="$(jq -r '[.results[] | select((.status == "ERROR" or .status == "SKIPPED") and (.summary | test("^no (changed|applicable)") | not)) | "\(.gate) (\(.summary))"] | if length == 0 then "none" else join("; ") end' "$TD/gates.json")"
OVERALL="$(jq -r .overall "$TD/gates.json")"
APPROVAL="$(jq -r '"\(.locked_by) at \(.locked_at) by running /mage:implement (plan risk \(.risk))"' "$TD/spec-lock.json")"
RISK="$(jq -r '.info[0] | capture("Diff risk: (?<r>\\w+)").r' "$TD/preflight.json")"
VERSION="$(jq -r .version "$PLUGIN/.claude-plugin/plugin.json")"
QA_HANDOFF="$(sed -n '/^### Summary of changes for testing/,/^## Progress log/p' "$SPEC" | sed '$d')"
PENDING="$(sed -n '/^## 5\. Pending/,/^## 6\./p' "$SPEC" | grep '^- \[ \]' | sed 's/^- \[ \] /- /')"
jq -R -s -r --arg qa "$QA_HANDOFF" --arg pending "$PENDING" --arg table "$TABLE" --arg meta "$META

**Overall: $OVERALL.** Not executed: $GAPS. Coverage: not measured." --arg appr "$APPROVAL" --arg risk "$RISK" --arg v "$VERSION" \
  'gsub("\\{\\{QA_HANDOFF\\}\\}"; $qa) | gsub("\\{\\{PENDING\\}\\}"; $pending) | gsub("\\{\\{GATES_TABLE\\}\\}"; $table) | gsub("\\{\\{GATES_META\\}\\}"; $meta) | gsub("\\{\\{APPROVAL\\}\\}"; $appr) | gsub("\\{\\{RISK\\}\\}"; $risk) | gsub("\\{\\{VERSION\\}\\}"; $v)' \
  "$ART/$T/pr-body.md.tmpl" >"$TD/pr.md"
head -c 1800 "$TD/pr.md"; echo; echo "   ..."
note "[DETERMINISTIC] PR creation and merge policy"
decision pre-bash "$(bash_payload 'git push -u origin feature/ACME-142-vip-loyalty-multiplier')"
decision pre-bash "$(bash_payload 'gh pr merge 1 --squash')"
note "No remote in the demo: PR prepared in $TD/pr.md, not created."
note "[DETERMINISTIC] ticket.sh re-runs the preflight itself before it records pr -> done (refuses when BLOCKED):"
bash "$S/ticket.sh" stage pr done --note "prepared, not created (no remote)" || { echo "pr -> done refused"; exit 1; }
note "[AI] commits AFTER the phase is marked, by path (never git add -A): the commit then holds the spec's final state"
git add app/code/Acme/Loyalty/etc app/code/Acme/Loyalty/Model app/code/Acme/Loyalty/README.md
git commit -qm "feat(Acme_Loyalty): VIP points multiplier and per-order cap" -m "VIP customer groups earn points x configurable multiplier; per-order cap applies after the multiplier (finance decision)." -m "Refs: $T"
git add app/code/Acme/Loyalty/Test dev/tools/smoke-loyalty.php "$SPEC"
git commit -qm "test(Acme_Loyalty): cover VIP multiplier, cap order and config parsing" -m "Refs: $T"
git log --oneline main..HEAD
note "[DETERMINISTIC] working tree after the commits (empty = nothing left behind) and preflight (evidence still matches the code):"
git status --short
bash "$S/pr-preflight.sh" | head -1

# --------------------------------------------------------------------------------------------- phase 7
step "PHASE 7 - [HUMAN] types: /mage:docs $T"
typed /mage:docs $T
phase docs
note "[AI] Module README already updated with the implementation (config table + formula); no ADR needed."
bash "$S/ticket.sh" stage docs done --note "module README updated" || { echo "phase transition refused - demo stops"; exit 1; }
note "[AI] one commit after the phase is marked: the spec in its final state (docs were already committed with the code)"
git add "$SPEC" && git commit -qm "docs($T): spec final state" -m "Refs: $T" && git log --oneline -1
git status --short

step "FINAL STATUS (/mage:status)"
bash "$S/ticket.sh" status
note "[DETERMINISTIC] where the time went (/mage:status shows this):"
bash "$S/ticket.sh" timing
note "The spec is the source of truth: state table + progress log ($SPEC, committed with the branch)"
state; sed -n '/^## Progress log/,$p' "$SPEC" | grep "^- "
echo; echo "Local evidence (.ai-workflow/$T, not in git):"; ls -1 ".ai-workflow/$T" | sed 's/^/   /'
echo "Audit log entries: $(grep -c . .ai-workflow/audit.jsonl)"; grep -E '"(PhaseCommand|SpecLocked)"' .ai-workflow/audit.jsonl | jq -c '{event, phase, ticket, by}' 
