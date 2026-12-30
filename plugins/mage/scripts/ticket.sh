#!/usr/bin/env bash
# ticket.sh - deterministic ticket workspace and phase tracking (no AI).
#
# Source of truth per ticket: <spec.dir>/<TICKET>.md (default specs/), committed with the branch. Its state block
# holds the phase states; it is written only by this script. Local, gitignored evidence lives in .ai-workflow/<TICKET>/;
# .ai-workflow/current = active ticket on this machine.
#
#   ticket.sh start <TICKET> [--title "..."] [--source "..."]
#                                    create the spec from the template, or resume from an existing one (never overwrites)
#   ticket.sh status [<TICKET>]
#   ticket.sh require <phase>        exit 1 unless earlier enabled phases are done (used by every phase command)
#   ticket.sh stage <phase> <done|skipped|failed|in_progress> [--note "..."]
#                                    marking a phase re-opens (status "stale") later phases that were already done
#   ticket.sh capture-diff [--base REF]   diff.patch + changed-files.txt for the read-only reviewers
#   ticket.sh timing [<TICKET>]      where the time went: runs and active minutes per phase (audit log), seconds per gate
#   ticket.sh close
#
# Phases (state model): spec implementation testing review verify pr docs
# Phase status: pending -> in_progress -> done | failed | skipped; done -> stale when an earlier phase changes.
#
# testing runs the fast checks before review (static gates, unit tests, build). verify runs once after review: the slow
# gates (integration, API, browser) and the tests of acceptance criteria that were deferred to it. verify is decided by the
# evidence, not by a claim: it is needed while gates.json lists deferred gates or ac-coverage.json lists deferred criteria,
# and it is marked "skipped" by this script when nothing was deferred.
#
# Phase commands only: start/require/stage/capture-diff need the phase grant that the UserPromptExpansion hook writes
# when the developer TYPES /mage:<phase> <KEY>. Without it (a normal prompt) they refuse. Finishing a phase
# (done/failed/skipped) consumes the grant.
# Spec lock: "stage implementation in_progress" records the SHA of the spec (spec-lock.json). Running /mage:implement is
# the developer's approval of the spec. Every later phase refuses to run if the spec changed since then.

# shellcheck source=lib/common.sh
. "$(dirname "$0")/lib/common.sh"
mage_require_deps

PHASES="spec implementation testing review verify pr docs"
CMD="${1:-}"; shift || true
PROJ="$(mage_project_dir)"
EFF="$(mage_eff "$PROJ")"
mage_scope_init "$EFF"
ADIR="$(mage_audit_dir "$PROJ" "$EFF")"
ADN="$(mage_audit_dir_name "$EFF")"
SDN="$(mage_spec_dir_name "$EFF")"

next_cmd() { # phase -> slash command
  case "$1" in implementation) echo implement ;; testing) echo test ;; *) echo "$1" ;; esac
}

set_ticket() { TICKET="$1"; TDIR="$ADIR/$1"; SPEC="$(mage_spec_file "$PROJ" "$EFF" "$1")"; }
need_ticket() {
  local t; t="$(mage_current_ticket "$PROJ" "$EFF")"
  if [ -z "$t" ]; then echo "No active ticket. Start or resume with /mage:spec <KEY> (or: ticket.sh start <KEY>)." >&2; exit 1; fi
  set_ticket "$t"
}

GRANT_FILE="$(mage_grant_file "$PROJ" "$EFF")"
enforce_on() { [ "$(mage_get "$EFF" workflow.enforce_phase_commands)" != "false" ]; }

# grant_check <phase|any> <ticket> - the developer typed the phase command for this ticket
grant_check() {
  enforce_on || return 0
  local want="$1" t="$2" g gp gt
  g="$(mage_grant "$PROJ" "$EFF")"
  gp="$(jq -r '.phase // empty' <<<"$g")"; gt="$(jq -r '.ticket // empty' <<<"$g")"
  if [ -n "$gp" ] && { [ "$want" = any ] || [ "$gp" = "$want" ]; } && { [ -z "$gt" ] || [ "$gt" = "$t" ]; }; then return 0; fi
  local cmd; if [ "$want" = any ]; then cmd="/mage:<phase> $t"; else cmd="/mage:$(next_cmd "$want") $t"; fi
  echo "Refusing: this phase was not started by a typed command. The developer must type $cmd themselves. A normal prompt cannot run a workflow phase.${gp:+ (Active command: /mage:$(next_cmd "$gp") ${gt}.)}" >&2
  exit 1
}

lock_file() { mage_lock_file "$PROJ" "$EFF" "$TICKET"; }
lock_status() { mage_jq -n -c --argjson s "$(mage_ticket_state "$PROJ" "$EFF")" 'include "mage"; spec_lock_status($s)'; }
lock_check() { # exit 1 unless the spec is unchanged since /mage:implement started
  local l; l="$(lock_status)"
  [ "$(jq -r .ok <<<"$l")" = "true" ] || { echo "STOP: $(jq -r .message <<<"$l")" >&2; exit 1; }
}
write_lock() {
  local g; g="$(mage_grant "$PROJ" "$EFF")"
  jq -n --arg t "$TICKET" --arg sha "$(mage_spec_sha "$SPEC")" --arg at "$(mage_now)"      --arg by "$(git -C "$PROJ" var GIT_AUTHOR_IDENT 2>/dev/null | sed -n 's/.*<\(.*\)>.*/\1/p' | grep . || whoami)"      --arg ga "$(jq -r '.id // .granted_at // ""' <<<"$g")" --arg risk "$(bash "$MAGE_SCRIPTS/classify-risk.sh" plan "$SPEC" --json 2>/dev/null | jq -r '.risk // "unknown"')"      '{ticket: $t, spec_sha256: $sha, locked_at: $at, locked_by: $by, grant_at: $ga, risk: $risk}' >"$(lock_file)"
  jq -n -c --arg t "$TICKET" --arg by "$(jq -r .locked_by "$(lock_file)")" --arg at "$(mage_now)"     '{ts: $at, event: "SpecLocked", agent: "workflow", ticket: $t, by: $by}' >>"$ADIR/audit.jsonl"
}

stages() { if [ -f "$SPEC" ]; then mage_jq -R -s -c 'include "mage"; spec_stages' "$SPEC"; else echo '{}'; fi; }
phase_status() { jq -r --arg p "$1" '.[$p].status // "pending"' <<<"$(stages)"; }
phase_enabled() { [ "$(mage_get "$EFF" "stages.$1.enabled")" != "false" ]; }

# spec.commit (default true): the spec is committed with the branch; false keeps it on the developer's machine
spec_committed() { [ "$(mage_get "$EFF" spec.commit)" != "false" ]; }
# Every phase change rewrites the state table in the spec. Once the branch has commits of its own, say when the spec in the
# working tree is ahead of the committed one, and what to do about it. Prints nothing when there is nothing to do.
spec_dirty_note() {
  spec_committed || return 0
  [ -f "$SPEC" ] || return 0
  local rel="$SDN/$TICKET.md" pr
  [ -n "$(git -C "$PROJ" status --porcelain -- "$rel" 2>/dev/null)" ] || return 0
  if [ "${1:-}" = now ]; then   # printed when pr/docs is marked: the phase's commit comes next
    echo "spec not committed: $rel now holds this phase's final state. Include it in this phase's commit (git add $rel), so nothing is left modified."
    return 0
  fi
  pr="$(phase_status pr)"
  if git -C "$PROJ" ls-files --error-unmatch -- "$rel" >/dev/null 2>&1; then
    case "$pr" in
      done) echo "spec not committed: $rel has changes that are not committed (state table or progress log). Commit it before you push: /mage:docs $TICKET does it in its commit, or: git add $rel && git commit -m \"docs($TICKET): spec state\"" ;;
      *) echo "spec not committed: $rel has uncommitted changes. That is expected until /mage:pr $TICKET, which commits it with the code." ;;
    esac
  elif [ "$pr" = "done" ]; then
    echo "spec not committed: $rel is not in git yet. Commit it with the change before you push (spec.commit is true)."
  fi
}

write_spec() { # stages-json [log-line]  - re-render the state block (and append to the progress log)
  mage_jq -R -s -j --arg t "$TICKET" --argjson st "$1" --argjson eff "$EFF" --arg log "${2:-}" \
    'include "mage"; spec_with_state(render_state($t; $st; $eff)) | if $log != "" then spec_append_log($log) else . end' \
    "$SPEC" >"$SPEC.tmp" && mv "$SPEC.tmp" "$SPEC"
}

case "$CMD" in
  start)
    T="${1:-}"; shift || true
    TITLE=""; SOURCE=""
    while [ $# -gt 0 ]; do case "$1" in --title) TITLE="$2"; shift 2 ;; --source) SOURCE="$2"; shift 2 ;; *) shift ;; esac; done
    case "$T" in ""|*[!A-Za-z0-9._-]*) echo "Ticket key may contain only letters, digits, '.', '_' and '-'." >&2; exit 1 ;; esac
    grant_check any "$T"
    set_ticket "$T"; mkdir -p "$TDIR/logs" "$(dirname "$SPEC")"
    if [ -f "$SPEC" ]; then
      echo "Resuming $T from $SDN/$T.md (existing spec kept)."
    else
      [ -z "$SOURCE" ] && SOURCE="$(mage_get "$EFF" ticketing.system)"
      BASE="$(mage_jq -n -r --argjson eff "$EFF" --arg e "${MAGE_BASE_BRANCH:-}" 'include "mage"; base_branch($eff; ""; $e)')"
      jq -R -s -j --arg t "$T" --arg title "${TITLE:-(title)}" --arg src "${SOURCE:-manual}" --arg base "$BASE" \
        --arg now "$(mage_now)" --arg v "$(mage_version)" \
        'gsub("\\{\\{TICKET\\}\\}"; $t) | gsub("\\{\\{TITLE\\}\\}"; $title) | gsub("\\{\\{SOURCE\\}\\}"; $src)
         | gsub("\\{\\{BASE\\}\\}"; $base) | gsub("\\{\\{CREATED\\}\\}"; $now) | gsub("\\{\\{VERSION\\}\\}"; $v)' \
        "$MAGE_ROOT/templates/artifacts/spec.md" >"$SPEC"
      write_spec '{}'
      echo "Created $SDN/$T.md"
    fi
    printf '%s' "$T" >"$ADIR/current"
    if [ "$(mage_get "$EFF" audit.commit_artifacts)" != "true" ]; then
      GI="$PROJ/.gitignore"
      grep -qxF "$ADN/" "$GI" 2>/dev/null || grep -qxF "$ADN" "$GI" 2>/dev/null || printf '\n# AI workflow artifacts (local audit trail)\n%s/\n' "$ADN" >>"$GI"
    fi
    if spec_committed; then echo "Active ticket: $T"; echo "Spec (source of truth, commit it): $SDN/$T.md"
    else
      # spec.commit = false: keep the spec out of "git status" on this machine without touching the project's .gitignore
      EX="$(git -C "$PROJ" rev-parse --git-path info/exclude 2>/dev/null)"
      if [ -n "$EX" ]; then
        case "$EX" in /*) ;; *) EX="$PROJ/$EX" ;; esac
        mkdir -p "$(dirname "$EX")" 2>/dev/null
        grep -qxF "$SDN/" "$EX" 2>/dev/null || printf '%s/\n' "$SDN" >>"$EX" 2>/dev/null
      fi
      echo "Active ticket: $T"; echo "Spec (source of truth, local only: spec.commit is false): $SDN/$T.md"
    fi
    echo "Local evidence: $ADN/$T/" ;;

  status)
    if [ -n "${1:-}" ]; then set_ticket "$1"; else need_ticket; fi
    if [ ! -f "$SPEC" ]; then echo "No spec for $TICKET at $SDN/$TICKET.md. Start with /mage:spec $TICKET." >&2; exit 1; fi
    ST="$(stages)"
    echo "Ticket $TICKET: $(head -1 "$SPEC" | sed "s/^# *$TICKET: *//")"
    echo "  spec file: $SDN/$TICKET.md"
    NEXT=""
    for ph in $PHASES; do
      if phase_enabled "$ph"; then st="$(jq -r --arg p "$ph" '.[$p].status // "pending"' <<<"$ST")"; dis=""; else st="disabled"; dis=" (disabled by project config)"; fi
      printf '  %-15s %-12s %s%s\n' "$ph" "$st" "$(jq -r --arg p "$ph" '.[$p].note // ""' <<<"$ST")" "$dis"
      if [ -z "$NEXT" ] && [ "$st" != "done" ] && [ "$st" != "skipped" ] && [ "$st" != "disabled" ]; then NEXT="$ph"; fi
    done
    mage_jq -n -r --argjson eff "$EFF" --argjson a "$(mage_phase_addons "$PROJ")" \
      'include "mage"; project_phase_steps($eff; $a)[] | "  project steps   \(.phase): \(phase_steps_text)"'
    for f in spec-lock.json test-results.md ac-coverage.json review.md security-review.md pr.md; do
      if [ -f "$TDIR/$f" ]; then echo "  [x] $ADN/$TICKET/$f"; else echo "  [ ] $ADN/$TICKET/$f"; fi
    done
    mage_verify_needed "$TDIR" | sed 's#^#  verify needed (after review): #' 
    if [ "$TICKET" = "$(mage_current_ticket "$PROJ" "$EFF")" ]; then
      echo "  spec: $(jq -r .message <<<"$(lock_status)")"
    else
      echo "  (not the active ticket on this machine; any phase command for $TICKET makes it active)"
    fi
    spec_dirty_note | sed 's#^#  #'
    if [ -n "$NEXT" ]; then echo "  next: /mage:$(next_cmd "$NEXT") $TICKET"; else echo "  next: all phases complete"; fi ;;

  require)
    need_ticket
    TARGET="${1:-}"
    case " $PHASES " in *" $TARGET "*) ;; *) echo "unknown phase '$TARGET'" >&2; exit 1 ;; esac
    grant_check "$TARGET" "$TICKET"
    MISSING=""
    for ph in $PHASES; do
      [ "$ph" = "$TARGET" ] && break
      phase_enabled "$ph" || continue
      [ "$TARGET" = docs ] && [ "$ph" = pr ] && continue   # docs may be written before or after the PR
      st="$(phase_status "$ph")"
      # verify is decided by the evidence: nothing deferred = nothing to verify, whatever the state table says
      if [ "$ph" = verify ]; then
        if [ -z "$(mage_verify_needed "$TDIR")" ]; then continue; fi
        [ "$st" = "done" ] || { MISSING="$MISSING $ph($st)"; continue; }
      fi
      [ "$st" = "done" ] || [ "$st" = "skipped" ] || MISSING="$MISSING $ph($st)"
    done
    if [ -n "$MISSING" ]; then
      FIRST="$(echo "$MISSING" | awk '{print $1}' | sed 's/(.*//')"
      echo "Cannot start '$TARGET' for $TICKET: earlier phase(s) not complete:$MISSING" >&2
      echo "Run /mage:$(next_cmd "$FIRST") $TICKET first (review its output before continuing)." >&2
      exit 1
    fi
    case "$TARGET" in testing|review|verify|pr|docs) lock_check ;; esac
    echo "OK: $TICKET is ready for $TARGET." ;;

  stage)
    need_ticket
    PH="${1:-}"; ST="${2:-}"; shift 2 || true
    NOTE=""; [ "${1:-}" = "--note" ] && NOTE="${2:-}"
    case " $PHASES " in *" $PH "*) ;; *) echo "Unknown phase '$PH'; expected: $PHASES" >&2; exit 1 ;; esac
    case "$ST" in done|skipped|failed|in_progress) ;; *) echo "status must be done|skipped|failed|in_progress" >&2; exit 1 ;; esac
    if { [ "$PH" = "testing" ] || [ "$PH" = "review" ]; } && [ "$ST" = "skipped" ]; then
      echo "The $PH phase is mandatory and cannot be skipped." >&2; exit 1
    fi
    if [ "$PH" = "verify" ] && [ "$ST" = "skipped" ] && [ -n "$(mage_verify_needed "$TDIR")" ]; then
      echo "verify cannot be skipped: $(mage_verify_needed "$TDIR" | tr '\n' ';')" >&2; exit 1
    fi
    [ -f "$SPEC" ] || { echo "No spec at $SDN/$TICKET.md. Run ticket.sh start $TICKET first." >&2; exit 1; }
    grant_check "$PH" "$TICKET"
    case "$PH" in
      implementation)
        # the first in_progress of each /mage:implement run locks the spec; later calls in the same run check it
        if [ "$ST" = "in_progress" ] && { [ ! -f "$(lock_file)" ] || [ "$(jq -r '.grant_at // ""' "$(lock_file)")" != "$(jq -r '.id // .granted_at // ""' <<<"$(mage_grant "$PROJ" "$EFF")")" ]; }; then
          write_lock
        else lock_check; fi ;;
      testing|review|verify|pr|docs) lock_check ;;
    esac
    # "done" is a claim about evidence, so the script checks the evidence - a skill instruction alone is not enough
    if [ "$ST" = "done" ]; then
      BASE_REF="$(mage_base_branch "$PROJ" "$EFF" "")"
      case "$PH" in
        testing)
          PROB="$(mage_gate_evidence_problem "$PROJ" "$EFF" "$TDIR" "$BASE_REF")"
          [ -z "$PROB" ] || { echo "Refusing testing -> done: $PROB. Run /mage:test (run-gates.sh) and fix failures first." >&2; exit 1; }
          # before review a criterion may be deferred to /mage:verify (browser, integration, api); verify and the PR preflight require all
          PROB="$(mage_ac_coverage_problem "$PROJ" "$TDIR" "$SPEC" 0)"
          [ -z "$PROB" ] || { echo "Refusing testing -> done: acceptance criteria not covered by tests: $PROB." >&2; exit 1; } ;;
        verify)
          PROB="$(mage_gate_evidence_problem "$PROJ" "$EFF" "$TDIR" "$BASE_REF" 1)"
          [ -z "$PROB" ] || { echo "Refusing verify -> done: $PROB. Run the full gate set in /mage:verify (run-gates.sh without --tier) and fix failures first." >&2; exit 1; }
          PROB="$(mage_ac_coverage_problem "$PROJ" "$TDIR" "$SPEC" 1)"
          [ -z "$PROB" ] || { echo "Refusing verify -> done: acceptance criteria not covered by tests: $PROB." >&2; exit 1; } ;;
        review)
          MISSING=""
          for R in review.md diff-review.md; do [ -f "$TDIR/$R" ] || MISSING="$MISSING $R"; done
          [ "$(mage_get "$EFF" review.security_review)" != "always" ] || [ -f "$TDIR/security-review.md" ] || MISSING="$MISSING security-review.md"
          [ -z "$MISSING" ] || { echo "Refusing review -> done: missing$MISSING in $ADN/$TICKET/. Run /mage:review first." >&2; exit 1; } ;;
        pr)
          if ! PF="$(bash "$MAGE_SCRIPTS/pr-preflight.sh" 2>&1)"; then
            printf 'Refusing pr -> done: PR preflight is BLOCKED.\n%s\n' "$PF" >&2; exit 1
          fi ;;
      esac
    fi
    NOW="$(mage_now)"
    WHO="$(git -C "$PROJ" config user.name 2>/dev/null || true)"
    NEW="$(mage_jq -c --arg p "$PH" --arg s "$ST" --arg n "$NOTE" --arg now "$NOW" 'include "mage"; set_stage($p; $s; $n; $now)' <<<"$(stages)")"
    # keep the verify row in line with the evidence: needed again -> pending; review passed with nothing deferred -> skipped
    if phase_enabled verify; then
      NEW="$(jq -c --arg vn "$(mage_verify_needed "$TDIR")" --arg now "$NOW" '(.verify.status // "pending") as $v
        | if $vn != "" and $v == "skipped" then .verify = {status: "pending", at: $now, note: "needed: tests or gates were deferred to after review"}
          elif $vn == "" and .review.status == "done" and ($v == "pending" or $v == "stale") then
            .verify = {status: "skipped", at: $now, note: "nothing was deferred to after review"}
          else . end' <<<"$NEW")"
    fi
    LINE="- $NOW $PH: $ST${NOTE:+ - $NOTE}${WHO:+ ($WHO)}"
    write_spec "$NEW" "$LINE"
    # a finished phase consumes the grant: the next phase needs its own typed command
    case "$ST" in done|failed|skipped) rm -f "$GRANT_FILE" ;; esac
    echo "$TICKET: $PH -> $ST"
    case "$PH:$ST" in pr:done|docs:done|docs:skipped) spec_dirty_note now ;; esac ;;

  capture-diff)
    need_ticket
    grant_check review "$TICKET"
    BASE=""; [ "${1:-}" = "--base" ] && BASE="${2:-}"
    BASE="$(mage_base_branch "$PROJ" "$EFF" "$BASE")"
    REF="$(git -C "$PROJ" merge-base "$BASE" HEAD 2>/dev/null)" || REF=""
    [ -z "$REF" ] && REF="HEAD"
    # only the files of this change are captured; unrelated working-tree files are listed apart and never reviewed
    CF=()
    while IFS= read -r f; do [ -n "$f" ] && CF+=("$f"); done < <({ mage_changed_files "$PROJ" "$BASE" "$ADN" "$SDN"; mage_deleted_files "$PROJ" "$BASE" "$ADN" "$SDN"; } | sort -u)
    : >"$TDIR/diff.patch"; : >"$TDIR/changed-files.txt"
    if [ ${#CF[@]} -gt 0 ]; then
      git -C "$PROJ" add --intent-to-add -- "${CF[@]}" >/dev/null 2>&1
      git -C "$PROJ" diff "$REF" -- "${CF[@]}" >"$TDIR/diff.patch"
      git -C "$PROJ" diff --name-status "$REF" -- "${CF[@]}" >"$TDIR/changed-files.txt"
    fi
    mage_local_only_files "$PROJ" "$BASE" "$ADN" "$SDN" >"$TDIR/local-only-files.txt"
    N="$(grep -c . "$TDIR/changed-files.txt" || true)"
    # scope check input for the diff-reviewer: changed files the spec's plan does not list
    FILES_J="$(awk '{print $NF}' "$TDIR/changed-files.txt" | jq -R . | jq -s -c 'map(select(length > 0))')"
    mage_jq -n -r --argjson f "$FILES_J" --rawfile s "$SPEC" 'include "mage"; unplanned_files($f; $s)[]' >"$TDIR/unplanned-files.txt"
    U="$(grep -c . "$TDIR/unplanned-files.txt" || true)"
    echo "Captured diff against ${REF:0:12} ($BASE): $N file(s) -> $ADN/$TICKET/diff.patch; $U not listed in the spec's plan -> unplanned-files.txt"
    L="$(grep -c . "$TDIR/local-only-files.txt" || true)"
    [ "$L" = 0 ] || echo "info: $L local file(s) are not part of this change and are not reviewed -> $ADN/$TICKET/local-only-files.txt" ;;

  timing)
    if [ -n "${1:-}" ]; then set_ticket "$1"; else need_ticket; fi
    echo "Timing for $TICKET (active time: gaps over 30 min between logged steps are not counted)"
    if [ -f "$ADIR/audit.jsonl" ]; then
      jq -R -s -r --arg t "$TICKET" '
        def secs: (.[0:19] + "Z") | fromdateiso8601;
        [ split("\n")[] | select(length > 0) | (try fromjson catch null) | select(. != null and .ticket == $t and .ts != null) ]
        | reduce .[] as $e ({cur: null, prev: null, ph: {}};
            ($e.ts | secs) as $ts
            | if $e.event == "PhaseCommand" then .cur = $e.phase | .prev = $ts | .ph[$e.phase].runs += 1
              elif .cur == null then .
              else (.cur) as $c | ($ts - (.prev // $ts)) as $gap
                | (if $gap <= 1800 and $gap > 0 then .ph[$c].active += $gap else . end)
                | .ph[$c].commands += ($e.seconds // 0) | .prev = $ts
              end)
        | .ph as $ph
        | "  phase            runs  active min  in commands (min)",
          (["spec", "implementation", "testing", "review", "verify", "pr", "docs"][] | select($ph[.] != null) | . as $p
            | "  \(($p + "                ")[0:16]) \((($ph[$p].runs // 0 | tostring) + "    ")[0:4])  \((((($ph[$p].active // 0) / 6 | round) / 10 | tostring) + "          ")[0:10])  \(((($ph[$p].commands // 0) / 6 | round) / 10))")' \
        "$ADIR/audit.jsonl"
    else echo "  no audit log at $ADN/audit.jsonl"; fi
    if [ -f "$TDIR/gates.json" ]; then
      echo "  last gate run ($(jq -r '.tier // "full"' "$TDIR/gates.json") tier):"
      jq -r '.results[] | "    \((.gate + "                    ")[0:20]) \(.status + "        " | .[0:9]) \(if .cached then "reused" else "\(.seconds // 0)s" end)"' "$TDIR/gates.json"
    fi ;;

  close)
    if [ -f "$ADIR/current" ]; then T="$(cat "$ADIR/current")"; rm -f "$ADIR/current"; echo "Closed active ticket $T. Spec and artifacts kept."; fi ;;

  *) echo "usage: ticket.sh start|status|require|stage|capture-diff|timing|close ..." >&2; exit 1 ;;
esac
