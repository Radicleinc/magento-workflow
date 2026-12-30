#!/usr/bin/env bash
# hooks.sh - deterministic safety layer, invoked by Claude Code hooks (../hooks/hooks.json)
#
#   hooks.sh pre-bash       PreToolUse  Bash                               -> allow / ask / deny
#   hooks.sh pre-file       PreToolUse  Read|Edit|Write|MultiEdit|NotebookEdit
#   hooks.sh post-edit      PostToolUse Edit|Write|MultiEdit               -> php -l / XML / JSON / ObjectManager checks
#   hooks.sh audit          PostToolUse (mutating tools)                   -> append to .ai-workflow/audit.jsonl
#   hooks.sh session-start  SessionStart                                   -> company rules + project summary
#   hooks.sh phase-grant    UserPromptExpansion (developer typed /mage:<phase>) -> writes .ai-workflow/phase-grant.json
#
# Phase grant: a workflow phase may only run when the developer typed its command. UserPromptExpansion fires only for
# commands a person types (Claude cannot trigger it; the phase skills also set disable-model-invocation), so the grant
# it writes is the proof. ticket.sh and the file/bash guards refuse phase work without a matching grant.
#
# Fail-safe: if jq is missing or anything unexpected happens, mutating checks answer "ask"
# (human confirms) and read checks fall back to a plain-text secret-file check.
# Hooks are a guardrail, not a sandbox; managed permission rules are the hard boundary.

# shellcheck source=lib/common.sh
. "$(dirname "$0")/lib/common.sh"

MODE="${1:-}"
INPUT="$(cat)"

decide() { # decision reason
  if mage_has_jq; then
    jq -n -c --arg d "$1" --arg r "[mage-guard] $2" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: $d, permissionDecisionReason: $r}}'
  else
    printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"%s","permissionDecisionReason":"[mage-guard] %s"}}\n' "$1" "$2"
  fi
  exit 0
}

no_jq_fallback() {
  case "$MODE" in
    pre-bash) decide ask "jq is not installed, so the safety guard cannot inspect this command. Confirm manually and install jq (see scripts/check-deps.sh)." ;;
    pre-file)
      if printf '%s' "$INPUT" | grep -Eq "$(printf '%s' "$MAGE_SECRET_ERE" | sed 's/\$//g')"; then
        decide deny "Secret file access blocked (jq missing; conservative check)."
      fi
      printf '%s' "$INPUT" | grep -Eq '"tool_name"[[:space:]]*:[[:space:]]*"Read"' && exit 0
      decide ask "jq is not installed, so the safety guard cannot inspect this edit. Confirm manually and install jq." ;;
    phase-grant) exit 0 ;;
    session-start) echo "WARNING: The company Magento workflow needs jq >= 1.6 and could not load. Safety hooks are in conservative mode. Run: bash \"$MAGE_SCRIPTS/check-deps.sh\"" ;;
  esac
  exit 0
}

mage_has_jq || no_jq_fallback

field() { jq -r "$1 // empty" <<<"$INPUT" 2>/dev/null; }

CWD="$(field .cwd)"
if [ -z "${CLAUDE_PROJECT_DIR:-}" ] && [ -n "$CWD" ]; then PROJ="$(mage_project_dir "$CWD")"; else PROJ="$(mage_project_dir)"; fi

# ticket state plus the session id of this hook call (a grant from another session does not count)
state_with_session() { # eff
  local st; st="$(mage_ticket_state "$PROJ" "$1")" || return 1
  jq -c --arg s "$(field .session_id)" '. + {session: $s}' <<<"$st"
}

# Command timing for the audit log: the start time is noted here and turned into "seconds" by the audit hook when the
# command ends (matched by the tool call id). Without an id nothing is recorded.
starts_dir() { echo "$(mage_audit_dir "$PROJ" "$1")/.starts"; }
tool_id() { field .tool_use_id | tr -cd 'A-Za-z0-9_-' | cut -c1-80; }
mark_start() { # eff
  [ "$(mage_get "$1" audit.enabled)" = "false" ] && return 0
  local id d; id="$(tool_id)"; [ -n "$id" ] || return 0
  d="$(starts_dir "$1")"; mkdir -p "$d" 2>/dev/null || return 0
  date +%s >"$d/$id" 2>/dev/null
  return 0
}

pre_bash() {
  local cmd eff out
  cmd="$(field .tool_input.command)"
  [ -z "$cmd" ] && exit 0
  eff="$(mage_eff "$PROJ")"
  mark_start "$eff"
  out="$(mage_jq -n -c --arg cmd "$cmd" --argjson eff "$eff" 'include "mage"; $cmd | check_bash($eff)')" || decide ask "guard error; manual confirmation required"
  if [ -z "$out" ] || [ "$out" = "null" ]; then
    out="$(mage_jq -n -c --arg cmd "$cmd" --argjson eff "$eff" --argjson st "$(state_with_session "$eff")" 'include "mage"; $cmd | check_bash_phase($eff; $st)')" \
      || decide ask "guard error; manual confirmation required"
  fi
  [ -z "$out" ] || [ "$out" = "null" ] && exit 0
  decide "$(jq -r .decision <<<"$out")" "$(jq -r .reason <<<"$out")"
}

pre_file() {
  local tool path rel real rel_real proj_real eff state out out2 gl
  tool="$(field .tool_name)"
  path="$(field '.tool_input.file_path // .tool_input.notebook_path // .tool_input.path')"
  gl="$(field .tool_input.glob)"
  [ -z "$path" ] && [ "$tool" = "Grep" ] && path="${CWD:-$PROJ}"
  [ -z "$path" ] && exit 0
  case "$path" in /*) ;; *) path="${CWD:-$PROJ}/$path" ;; esac
  rel="$(mage_relpath "$path" "$PROJ")"
  # symlinks: check the requested path AND the file it resolves to (deny if either is protected)
  real="$(mage_realpath "$path")"
  proj_real="$(cd -P "$PROJ" 2>/dev/null && pwd -P)"
  rel_real="$(mage_relpath "$real" "${proj_real:-$PROJ}")"
  if ! eff="$(mage_eff "$PROJ")" || ! state="$(state_with_session "$eff")"; then guard_failed "$tool" "$path $real"; fi
  if [ "$tool" = "Grep" ]; then
    # Grep reads file contents: a secret file, the app/etc directory, or a glob naming a secret file is denied.
    # Recursive searches elsewhere rely on Claude Code applying Read deny rules to Grep (managed settings).
    out="$(mage_jq -n -c --arg r "$rel" --arg rr "$rel_real" --arg g "$gl" --argjson eff "$eff" 'include "mage"; grep_check($r; $rr; $g; $eff)')" \
      || guard_failed "$tool" "$path $real"
  else
    local q='include "mage"; check_file($tool; (if $rel == "" then null else $rel end); $abs; $eff; $st)'
    out="$(mage_jq -n -c --arg tool "$tool" --arg rel "$rel" --arg abs "$path" --argjson eff "$eff" --argjson st "$state" "$q")" \
      || guard_failed "$tool" "$path $real"
    if [ "$real" != "$path" ]; then
      out2="$(mage_jq -n -c --arg tool "$tool" --arg rel "$rel_real" --arg abs "$real" --argjson eff "$eff" --argjson st "$state" "$q")" \
        || guard_failed "$tool" "$path $real"
      out="$(jq -n -c --argjson a "${out:-null}" --argjson b "${out2:-null}" '
        def rank: if . == null then 0 elif .decision == "ask" then 1 else 2 end;
        if ($b | rank) > ($a | rank) then ($b | .reason = "(via symlink) " + .reason) else $a end')"
    fi
  fi
  [ -z "$out" ] || [ "$out" = "null" ] && exit 0
  decide "$(jq -r .decision <<<"$out")" "$(jq -r .reason <<<"$out")"
}

# The guard could not evaluate the request: fail closed for anything that looks like a secret, ask otherwise.
guard_failed() { # tool paths
  if printf '%s' "$2" | grep -Eq "$MAGE_SECRET_ERE"; then decide deny "guard error; access to a protected file is denied"; fi
  decide ask "guard error ($1); manual confirmation required"
}

post_edit() {
  local path rel eff problems="" notes="" ext
  path="$(field .tool_input.file_path)"
  [ -n "$path" ] && [ -f "$path" ] || exit 0
  rel="$(mage_relpath "$path" "$PROJ")"
  [ -z "$rel" ] && exit 0
  eff="$(mage_eff "$PROJ")"
  ext="${path##*.}"
  case "$ext" in
    php|phtml)
      mage_php_lint "$PROJ" "$eff" "$rel"
      case "$LINT_STATUS" in
        syntax) problems="${problems}- PHP syntax error ($LINT_RUNTIME):
$LINT_OUT
" ;;
        norun) notes="${notes}PHP lint not run for $rel: $LINT_OUT. /mage:test will report it. " ;;
      esac
      if [ "$ext" = "php" ] && ! printf '%s' "$path" | grep -q '/Test/'; then
        grep -q 'ObjectManager::getInstance()' "$path" && problems="${problems}- Direct ObjectManager::getInstance() usage - use constructor dependency injection (company standard).
"
        grep -Eq '(^|[^[:alnum:]_>:$])(var_dump|print_r|dd|dump)[[:space:]]*\(' "$path" && problems="${problems}- Debug output call (var_dump/print_r/dd) left in code.
"
      fi ;;
    xml)
      mage_xml_check "$PROJ" "$eff" "$rel"
      case "$XML_STATUS" in
        bad) problems="${problems}- XML is not well-formed: $XML_OUT
" ;;
        norun) notes="${notes}XML not validated for $rel: $XML_OUT. " ;;
      esac ;;
    json)
      jq -e . "$path" >/dev/null 2>&1 || problems="${problems}- JSON is invalid.
" ;;
  esac
  if [ -n "$problems" ]; then
    printf '[mage-guard] Post-edit checks failed for %s:\n%sFix before continuing.\n' "$path" "$problems" >&2
    exit 2
  fi
  # a check that could not run is never silent: tell Claude (it must not claim the file was validated)
  if [ -n "$notes" ]; then
    jq -n -c --arg m "[mage-guard] $notes" '{hookSpecificOutput: {hookEventName: "PostToolUse", additionalContext: $m}}'
  fi
  exit 0
}

audit() {
  local eff adir ticket
  eff="$(mage_eff "$PROJ")"
  [ "$(mage_get "$eff" audit.enabled)" = "false" ] && exit 0
  adir="$(mage_audit_dir "$PROJ" "$eff")"
  mkdir -p "$adir"
  ticket="$(mage_current_ticket "$PROJ" "$eff")"
  local rel="" id sf secs="" t0
  rel="$(mage_relpath "$(field .tool_input.file_path)" "$PROJ")"
  id="$(tool_id)"
  if [ -n "$id" ]; then
    sf="$(starts_dir "$eff")/$id"
    if [ -f "$sf" ]; then t0="$(tr -cd '0-9' <"$sf")"; [ -n "$t0" ] && secs=$(( $(date +%s) - t0 )); rm -f "${sf:?}"; fi
  fi
  mage_jq -c --arg ts "$(mage_now)" --arg ticket "$ticket" --arg rel "$rel" --arg secs "$secs" 'include "mage";
    { ts: $ts, session: .session_id, event: .hook_event_name, agent: (.agent_type // "main"), tool: .tool_name,
      ticket: (if $ticket == "" then null else $ticket end),
      target: (if $rel == "" then null else $rel end),
      command: (.tool_input.command // null | if . == null then null else redact end),
      seconds: (if $secs == "" then null else ($secs | tonumber) end),
      exit_code: (.tool_response.exit_code? // null) } | with_entries(select(.value != null))' <<<"$INPUT" >>"$adir/audit.jsonl" 2>/dev/null
  exit 0
}

session_start() {
  [ -f "$MAGE_ROOT/context/company-core.md" ] && cat "$MAGE_ROOT/context/company-core.md"
  echo
  bash "$MAGE_SCRIPTS/mage-config.sh" summary --project "$PROJ" 2>/dev/null || echo "Magento workflow: project summary unavailable."
  local eff ticket st sdn spec br f k
  eff="$(mage_eff "$PROJ")"
  mage_jq -n -r --argjson eff "$eff" --argjson a "$(mage_phase_addons "$PROJ")" 'include "mage"; project_phase_steps($eff; $a)
    | select(length > 0) | "- Project phase steps (each phase runs them before it is marked done): " + (map("\(.phase): \(phase_steps_text)") | join(" | "))'
  sdn="$(mage_spec_dir_name "$eff")"
  ticket="$(mage_current_ticket "$PROJ" "$eff")"
  if [ -n "$ticket" ]; then
    spec="$(mage_spec_file "$PROJ" "$eff" "$ticket")"
    st="$(mage_jq -n -r --argjson s "$(mage_ticket_state "$PROJ" "$eff")" 'include "mage"; spec_lock_status($s).message')"
    echo
    echo "## Active ticket: $ticket"
    echo "- Source of truth: \`$sdn/$ticket.md\`. Read it before working on this ticket (state, requirement, decisions, plan, progress log). Do not rely on memory of earlier sessions."
    echo "- Spec: $st"
    if [ -f "$spec" ]; then
      sed -n '/<!-- mage:state:start/,/<!-- mage:state:end -->/p' "$spec" | grep -v '^<!--'
    else
      echo "- The spec file is missing. The developer should run /mage:spec $ticket."
    fi
    echo "- Phases run only when the developer types the phase command (/mage:spec, /mage:implement, ...). If the developer asks for phase work in a normal prompt, do not do it: name the command to type."
  else
    # handover / fresh clone: no active ticket here, but the branch may belong to a ticket with a committed spec
    br="$(git -C "$PROJ" rev-parse --abbrev-ref HEAD 2>/dev/null || true)"
    for f in "$PROJ/$sdn"/*.md; do
      [ -f "$f" ] || continue
      k="$(basename "$f" .md)"
      case "/$br-" in *[/-]"$k"-*) echo; echo "- Branch \`$br\` has a spec: \`$sdn/$k.md\`. To resume, the developer runs \`/mage:status $k\`, then the Next command it shows." ;; esac
    done
  fi
  exit 0
}

# UserPromptExpansion: the developer typed a /mage: command -> record which phase (and ticket) it authorises
phase_grant() {
  local name args src sid eff adir phase ticket
  name="$(field .command_name)"; args="$(field .command_args)"; src="$(field .command_source)"; sid="$(field .session_id)"
  [ "$(field .expansion_type)" = "slash_command" ] || exit 0
  case "$src" in ""|plugin) ;; *) exit 0 ;; esac
  case "$name" in
    mage:spec) phase=spec ;; mage:implement) phase=implementation ;; mage:test) phase=testing ;;
    mage:review) phase=review ;; mage:verify) phase=verify ;; mage:pr) phase="pr" ;; mage:docs) phase=docs ;; mage:onboard) phase=onboard ;;
    *) exit 0 ;;   # mage:status is read-only and leaves the active grant alone
  esac
  eff="$(mage_eff "$PROJ")"; adir="$(mage_audit_dir "$PROJ" "$eff")"
  mkdir -p "$adir"
  ticket="$(printf '%s' "$args" | awk '{print $1}')"
  case "$ticket" in *[!A-Za-z0-9._-]*|--*) ticket="" ;; esac
  [ "$phase" = onboard ] && ticket=""
  [ -z "$ticket" ] && [ "$phase" != onboard ] && ticket="$(mage_current_ticket "$PROJ" "$eff")"
  # start markers of commands that never finished (denied, interrupted) are dropped after a day
  [ -d "$adir/.starts" ] && find "$adir/.starts" -type f -mmin +1440 -delete 2>/dev/null
  jq -n --arg p "$phase" --arg t "$ticket" --arg s "$sid" --arg at "$(mage_now)" --arg c "/$name" --arg id "$(date +%s)-$$-$RANDOM" \
    '{id: $id, phase: $p, ticket: (if $t == "" then null else $t end), session_id: $s, granted_at: $at, command: $c}' >"$adir/phase-grant.json"
  # the arguments say why a phase was run again (step numbers, feedback); kept redacted and short
  mage_jq -n -c --arg p "$phase" --arg t "$ticket" --arg s "$sid" --arg at "$(mage_now)" --arg a "$args" 'include "mage";
    {ts: $at, session: $s, event: "PhaseCommand", agent: "human", phase: $p, ticket: (if $t == "" then null else $t end),
     args: ($a | redact | .[0:200])} | with_entries(select(.value != null and .value != ""))' >>"$adir/audit.jsonl" 2>/dev/null
  exit 0
}

case "$MODE" in
  phase-grant) phase_grant ;;
  pre-bash) pre_bash ;;
  pre-file) pre_file ;;
  post-edit) post_edit ;;
  audit) audit ;;
  session-start) session_start ;;
  *) echo "usage: hooks.sh pre-bash|pre-file|post-edit|audit|session-start|phase-grant" >&2; exit 1 ;;
esac
exit 0
