#!/usr/bin/env bash
# shellcheck disable=SC2034  # this library sets globals (LINT_*, XML_*, MAGE_REF) that callers read
# common.sh - shared helpers for the Magento AI workflow shell scripts.
#
# Portability contract (checked by tests/run-tests.sh with shellcheck):
#   * bash 3.2+ (macOS default), GNU/BSD coreutils, Git Bash on Windows
#   * no associative arrays, no mapfile/readarray, no ${var,,}, no `set -u` (empty-array bug in old bash)
#   * external tools: jq >= 1.6, git; optional: php, xmllint, script
# All decision logic lives in lib/mage.jq; shell only gathers facts and runs commands.

MAGE_SCRIPTS="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MAGE_ROOT="${CLAUDE_PLUGIN_ROOT:-$(cd "$MAGE_SCRIPTS/.." && pwd)}"
[ -d "$MAGE_ROOT/scripts/lib" ] || MAGE_ROOT="$(cd "$MAGE_SCRIPTS/.." && pwd)"
MAGE_LIB="$MAGE_SCRIPTS/lib"
MAGE_COMPANY="$MAGE_ROOT/config/company-defaults.json"

mage_jq() { jq -L "$MAGE_LIB" "$@"; }

mage_has_jq() {
  command -v jq >/dev/null 2>&1 || return 1
  jq -n '"a" | test("a")' >/dev/null 2>&1 || return 1
  # need jq >= 1.6 (--rawfile, ltrimstr on paths, regex)
  case "$(jq --version 2>/dev/null)" in jq-1.[0-5]|jq-1.[0-5].*) return 1 ;; esac
  return 0
}

mage_require_deps() {
  if ! mage_has_jq; then
    echo "mage: jq >= 1.6 is required. Install: macOS 'brew install jq' (preinstalled on macOS 15+), Debian/Ubuntu 'sudo apt-get install jq', Windows 'winget install jqlang.jq'. Then re-run. (Details: scripts/check-deps.sh)" >&2
    exit 4
  fi
}

mage_version() { jq -r '.version // "0.0.0"' "$MAGE_ROOT/.claude-plugin/plugin.json" 2>/dev/null || echo "0.0.0"; }

# project_dir [start] - CLAUDE_PROJECT_DIR, else nearest parent with .claude/magento-workflow.json or .git
mage_project_dir() {
  if [ -z "${1:-}" ] && [ -n "${CLAUDE_PROJECT_DIR:-}" ] && [ -d "$CLAUDE_PROJECT_DIR" ]; then
    (cd "$CLAUDE_PROJECT_DIR" && pwd); return
  fi
  local start="${1:-$PWD}" cur
  cur="$(cd "$start" 2>/dev/null && pwd)" || cur="$PWD"
  local d="$cur"
  while :; do
    if [ -f "$d/.claude/magento-workflow.json" ] || [ -e "$d/.git" ]; then echo "$d"; return; fi
    [ "$d" = "/" ] && break
    d="$(dirname "$d")"
  done
  echo "$cur"
}

# json_file_or_null <file> - prints file content if valid JSON, "null" if missing; returns 2 if invalid
mage_json_or_null() {
  if [ ! -f "$1" ]; then echo null; return 0; fi
  if jq -e . "$1" >/dev/null 2>&1; then cat "$1"; return 0; fi
  echo null; return 2
}

# phase_addons <proj> -> JSON array of the basenames of .claude/mage/phases/*.md
mage_phase_addons() {
  local f out="[]"
  for f in "$1"/.claude/mage/phases/*.md; do
    [ -f "$f" ] || continue
    out="$(jq -c --arg n "$(basename "$f" .md)" '. + [$n]' <<<"$out")"
  done
  echo "$out"
}

# Gather filesystem facts for project cross-checks (agents, skills, mcp, settings, review rule files)
mage_facts() {
  local proj="$1" f name agents="[]" pagents="[]" pskills="[]" cskills="[]" missing="[]" mcp="[]" settings=null
  for f in "$MAGE_ROOT"/agents/*.md; do
    [ -f "$f" ] || continue
    name="$(sed -n 's/^name:[[:space:]]*//p' "$f" | head -1)"
    agents="$(jq -c --arg n "${name:-$(basename "$f" .md)}" '. + [$n]' <<<"$agents")"
  done
  for f in "$MAGE_ROOT"/skills/*/SKILL.md; do
    [ -f "$f" ] || continue
    cskills="$(jq -c --arg n "$(basename "$(dirname "$f")")" '. + [$n]' <<<"$cskills")"
  done
  for f in "$proj"/.claude/agents/*.md; do
    [ -f "$f" ] || continue
    name="$(sed -n 's/^name:[[:space:]]*//p' "$f" | head -1)"
    pagents="$(jq -c --arg n "${name:-$(basename "$f" .md)}" --arg f "$(basename "$f")" '. + [{name: $n, file: $f}]' <<<"$pagents")"
  done
  for f in "$proj"/.claude/skills/*/SKILL.md; do
    [ -f "$f" ] || continue
    pskills="$(jq -c --arg n "$(basename "$(dirname "$f")")" '. + [$n]' <<<"$pskills")"
  done
  if [ -f "$proj/.claude/magento-workflow.json" ]; then
    while IFS= read -r f; do
      [ -n "$f" ] && [ ! -f "$proj/$f" ] && missing="$(jq -c --arg n "$f" '. + [$n]' <<<"$missing")"
    done < <(jq -r '.extensions.review_rules[]? // empty' "$proj/.claude/magento-workflow.json" 2>/dev/null)
  fi
  [ -f "$proj/.mcp.json" ] && mcp="$(jq -c '(.mcpServers // {}) | keys' "$proj/.mcp.json" 2>/dev/null || echo '[]')"
  [ -f "$proj/.claude/settings.json" ] && settings="$(jq -c . "$proj/.claude/settings.json" 2>/dev/null || echo null)"
  jq -n -c --argjson a "$agents" --argjson s "$cskills" --argjson pa "$pagents" --argjson ps "$pskills" \
     --argjson m "$missing" --argjson mcp "$mcp" --argjson st "$settings" --argjson ad "$(mage_phase_addons "$proj")" \
     '{company_agents: $a, company_skills: $s, project_agents: $pa, project_skills: $ps, missing_review_rules: $m, mcp_servers: $mcp, settings: $st, phase_addons: $ad}'
}

# mage_resolve <proj> -> {effective, issues}; file-level JSON errors are reported as issues
mage_resolve() {
  local proj="$1" project local_ errs="[]" rc
  project="$(mage_json_or_null "$proj/.claude/magento-workflow.json")"; rc=$?
  [ $rc -eq 2 ] && errs="$(jq -c '. + [{level:"error",path:".claude/magento-workflow.json",message:"Invalid JSON - file ignored, company defaults apply",source:"file"}]' <<<"$errs")"
  local_="$(mage_json_or_null "$proj/.claude/magento-workflow.local.json")"; rc=$?
  [ $rc -eq 2 ] && errs="$(jq -c '. + [{level:"error",path:".claude/magento-workflow.local.json",message:"Invalid JSON - file ignored",source:"file"}]' <<<"$errs")"
  mage_jq -n --slurpfile c "$MAGE_COMPANY" --argjson p "$project" --argjson l "$local_" \
    --arg v "$(mage_version)" --argjson f "$(mage_facts "$proj")" --argjson e "$errs" --arg d "$proj" \
    'include "mage"; resolve($c[0]; $p; $l; $v; $f) | .effective._meta.project_dir = $d | .issues = $e + .issues'
}

# mage_eff <proj> -> effective config (never fails: falls back to company defaults)
mage_eff() {
  local out
  out="$(mage_resolve "$1" 2>/dev/null | jq -c '.effective' 2>/dev/null)"
  if [ -n "$out" ] && [ "$out" != "null" ]; then echo "$out"; else jq -c . "$MAGE_COMPANY"; fi
}

mage_get() { jq -r --arg p "$2" 'getpath($p | split(".")) | if . == null then empty elif type == "array" or type == "object" then tojson else . end' <<<"$1"; }

mage_sha256() { # stdin -> hex digest
  if command -v sha256sum >/dev/null 2>&1; then sha256sum | awk '{print $1}'
  else shasum -a 256 | awk '{print $1}'; fi
}

mage_audit_dir() { echo "$1/$(mage_get "$2" audit.dir | sed 's#/*$##')"; }
mage_audit_dir_name() { local d; d="$(mage_get "$1" audit.dir)"; echo "${d:-.ai-workflow}"; }

mage_current_ticket() { # proj eff
  local f; f="$(mage_audit_dir "$1" "$2")/current"
  [ -f "$f" ] || return 0
  local t; t="$(tr -d '[:space:]' <"$f")"
  case "$t" in *[!A-Za-z0-9._-]*|"") return 0 ;; esac
  echo "$t"
}

# spec file: <spec.dir>/<TICKET>.md - the ticket's committed source of truth (state, requirement, decisions, plan)
mage_spec_dir_name() { local d; d="$(mage_get "$1" spec.dir | sed 's#/*$##')"; echo "${d:-specs}"; }
mage_spec_file() { echo "$1/$(mage_spec_dir_name "$2")/$3.md"; } # proj eff ticket

# plan_text <spec file> - the approved "Technical plan" section (normalised), empty if not written yet
mage_plan_text() { [ -f "$1" ] && mage_jq -R -s -j 'include "mage"; plan_section // empty' "$1"; }

# base branch for the active ticket: explicit > MAGE_BASE_BRANCH > spec "Base branch" > config > origin/main
mage_base_branch() { # proj eff [explicit]
  local t spec="" sf
  t="$(mage_current_ticket "$1" "$2")"
  if [ -n "$t" ]; then
    sf="$(mage_spec_file "$1" "$2" "$t")"
    [ -f "$sf" ] && spec="$(mage_jq -R -s -r 'include "mage"; spec_base_branch // empty' "$sf")"
  fi
  mage_jq -n -r --argjson eff "$2" --arg x "${3:-}" --arg e "${MAGE_BASE_BRANCH:-}" --arg s "$spec" 'include "mage"; base_branch($eff; $x; $e; $s)'
}

# spec_sha <spec file> - SHA-256 of the part of the spec that /mage:implement locks (see spec_locked_text in mage.jq)
mage_spec_sha() { [ -f "$1" ] && mage_jq -R -s -j 'include "mage"; spec_locked_text' "$1" | mage_sha256; }

# phase grant: written by the UserPromptExpansion hook when the developer types /mage:<cmd>; never by Claude
mage_grant_file() { echo "$(mage_audit_dir "$1" "$2")/phase-grant.json"; } # proj eff
mage_grant() { local f; f="$(mage_grant_file "$1" "$2")"; if [ -f "$f" ]; then jq -c . "$f" 2>/dev/null || echo null; else echo null; fi; }
# spec lock: written by ticket.sh when /mage:implement starts
mage_lock_file() { echo "$(mage_audit_dir "$1" "$2")/$3/spec-lock.json"; } # proj eff ticket

# ticket state JSON for guard checks: {ticket, plan, plan_sha, spec_sha, lock, grant}
mage_ticket_state() {
  local proj="$1" eff="$2" t sf txt plan=null sha=null ssha=null lock=null grant lf
  grant="$(mage_grant "$proj" "$eff")"
  t="$(mage_current_ticket "$proj" "$eff")"
  if [ -z "$t" ]; then jq -n -c --argjson g "$grant" '{ticket: null, plan: null, plan_sha: null, spec_sha: null, lock: null, grant: $g}'; return; fi
  sf="$(mage_spec_file "$proj" "$eff" "$t")"
  txt="$(mage_plan_text "$sf")"
  if [ -n "$txt" ]; then plan="$(printf '%s' "$txt" | jq -Rs .)"; sha="\"$(printf '%s' "$txt" | mage_sha256)\""; fi
  [ -f "$sf" ] && ssha="\"$(mage_spec_sha "$sf")\""
  lf="$(mage_lock_file "$proj" "$eff" "$t")"
  [ -f "$lf" ] && lock="$(jq -c . "$lf" 2>/dev/null || echo null)"
  jq -n -c --arg t "$t" --argjson p "$plan" --argjson s "$sha" --argjson ss "$ssha" --argjson l "$lock" --argjson g "$grant" \
    '{ticket: $t, plan: $p, plan_sha: $s, spec_sha: $ss, lock: $l, grant: $g}'
}

# ac_coverage_problem <proj> <tdir> <spec> - empty when every acceptance criterion in the spec is covered by a test that
# exists and names the criterion, or by a justified manual check (.ai-workflow/<T>/ac-coverage.json, written by /mage:test).
# final=0 (/mage:test, before review) also accepts criteria deferred to /mage:verify; final=1 (default) does not.
mage_ac_coverage_problem() { # proj tdir spec [final]
  local proj="$1" tdir="$2" spec="$3" final="${4:-1}" acs cov checks="[]" ac file ex mn
  acs="$(mage_jq -R -s -c 'include "mage"; spec_acs' "$spec")"
  [ "$acs" = "[]" ] && { echo "the spec has no acceptance criteria (AC1, AC2 ...) to test against"; return; }
  [ -f "$tdir/ac-coverage.json" ] || { echo "ac-coverage.json is missing (every acceptance criterion needs a test)"; return; }
  cov="$(jq -c . "$tdir/ac-coverage.json" 2>/dev/null)" || { echo "ac-coverage.json is not valid JSON"; return; }
  while IFS="$(printf '\t')" read -r ac file; do
    [ -n "$ac" ] || continue
    ex=false; mn=false
    case "$file" in /*|*..*) ;; *) if [ -f "$proj/$file" ]; then ex=true; grep -qF "$ac" "$proj/$file" && mn=true; fi ;; esac
    checks="$(jq -c --arg a "$ac" --arg f "$file" --argjson e "$ex" --argjson m "$mn" '. + [{ac: $a, file: $f, exists: $e, mentions: $m}]' <<<"$checks")"
  done < <(jq -r '.criteria[]? | .ac as $a | (.tests // [])[] | [$a, .file] | @tsv' <<<"$cov")
  mage_jq -n -r --argjson a "$acs" --argjson c "$cov" --argjson k "$checks" --argjson fin "$([ "$final" = 0 ] && echo false || echo true)" \
    'include "mage"; ac_coverage_problems($a; $c; $k; $fin) | join("; ")'
}

# what was deferred to /mage:verify (after review): slow gates the /mage:test run did not execute, and acceptance criteria
# whose browser/integration/api test is not written yet. Prints one line per kind; empty = nothing to verify.
mage_verify_needed() { # tdir
  local tdir="$1" g a
  if [ -f "$tdir/gates.json" ]; then
    g="$(jq -r '(.deferred // []) | join(", ")' "$tdir/gates.json" 2>/dev/null)"
    [ -n "$g" ] && echo "gates deferred to after review: $g"
  fi
  if [ -f "$tdir/ac-coverage.json" ]; then
    a="$(mage_jq -r 'include "mage"; ac_deferred(.) | join(", ")' "$tdir/ac-coverage.json" 2>/dev/null)"
    [ -n "$a" ] && echo "acceptance criteria with a deferred test: $a"
  fi
  return 0
}

# lexical path normalisation (target may not exist yet)
mage_normpath() {
  local path="$1" out="" part IFS='/'
  case "$path" in /*) ;; *) path="$PWD/$path" ;; esac
  for part in $path; do
    case "$part" in
      ""|.) ;;
      ..) out="${out%/*}" ;;
      *) out="$out/$part" ;;
    esac
  done
  echo "${out:-/}"
}

# realpath <path> - follows symlinks (file and directories); prints the input unchanged if it doesn't exist
mage_realpath() {
  local p="$1" n=0 t
  while [ -L "$p" ] && [ $n -lt 40 ]; do
    t="$(readlink "$p")"
    case "$t" in /*) p="$t" ;; *) p="$(dirname "$p")/$t" ;; esac
    n=$((n + 1))
  done
  if [ -d "$p" ]; then (cd -P "$p" 2>/dev/null && pwd -P) || echo "$p"
  elif [ -e "$p" ]; then
    t="$(cd -P "$(dirname "$p")" 2>/dev/null && pwd -P)" && printf '%s/%s\n' "$t" "$(basename "$p")" || echo "$p"
  else echo "$p"; fi
}

# crude, jq-free secret check used when the guard itself cannot run (fail closed)
export MAGE_SECRET_ERE='app/etc/env\.php|auth\.json|(^|/)\.env($|\.)|\.(pem|key|p12|pfx)$|id_(rsa|ed25519|ecdsa)|\.npmrc|\.netrc|\.ssh/|\.aws/|app/etc/?$'

# relpath <path> <proj> -> project-relative POSIX path, or empty if outside
mage_relpath() {
  local abs proj
  [ -z "$1" ] && return 0
  case "$1" in /*) abs="$(mage_normpath "$1")" ;; *) abs="$(mage_normpath "$2/$1")" ;; esac
  proj="$(mage_normpath "$2")"
  case "$abs" in
    "$proj") echo "." ;;
    "$proj"/*) echo "${abs#"$proj"/}" ;;
  esac
}

# ---------------------------------------------------------------- the change set of a ticket
# A developer's working tree also holds files that have nothing to do with the ticket (a local app/etc/config.php edit, a
# generated theme file, a scratch script). They must not fail a gate, raise the risk or count as unplanned work.
#
# workflow.change_set = "ticket" (default): a changed or untracked file belongs to the change when it is
#   - committed on the branch, or staged (git add is the developer's way to include a hand-made change),
#   - listed in the spec's "Files likely to change",
#   - written by a workflow session for this ticket (Edit/Write records in the audit log), or
#   - inside a module or theme (nearest registration.php) that holds one of the files above.
#   Every other working-tree file is "local only": reported, never checked, never blocking.
#   Without a plan and without audit records there is nothing to judge by, so every file counts.
# workflow.change_set = "worktree": every changed and untracked file counts (the behaviour before 1.9).
# The audit log must be on for "ticket" (it is locked on by company policy); without it the mode is "worktree".
mage_scope_init() { # eff   - call once per script, before mage_changed_files
  MAGE_CHANGE_SET="$(mage_get "$1" workflow.change_set)"
  [ "$MAGE_CHANGE_SET" = "worktree" ] || MAGE_CHANGE_SET=ticket
  [ "$(mage_get "$1" audit.enabled)" = "false" ] && MAGE_CHANGE_SET=worktree
  export MAGE_CHANGE_SET
}

# every changed (vs merge-base) and untracked file, without the audit dir and the spec dir; sets MAGE_REF
mage_worktree_files() { # proj base audit_dir_name [spec_dir_name]
  local proj="$1" base="$2" adn="$3" sdn="${4:-specs}"
  MAGE_REF="$(git -C "$proj" merge-base "$base" HEAD 2>/dev/null)" || MAGE_REF=""
  [ -z "$MAGE_REF" ] && MAGE_REF="HEAD"
  {
    git -C "$proj" diff --name-only --diff-filter=ACMR "$MAGE_REF" 2>/dev/null
    git -C "$proj" ls-files --others --exclude-standard 2>/dev/null
  } | grep -v -e "^$adn/" -e "^$sdn/" | sort -u | while IFS= read -r f; do [ -f "$proj/$f" ] && echo "$f"; done
}

# the files that certainly belong to the ticket (see above), plus "<dir>/" lines for their module roots.
# Prints nothing when there is no plan and no audit record to judge by.
mage_scope_seeds() { # proj ref audit_dir_name spec_dir_name
  local proj="$1" ref="$2" adn="$3" sdn="$4" t spec basis seeds f d
  t="${MAGE_SCOPE_TICKET:-}"
  [ -z "$t" ] && [ -f "$proj/$adn/current" ] && t="$(tr -d '[:space:]' <"$proj/$adn/current")"
  case "$t" in *[!A-Za-z0-9._-]*|"") return 0 ;; esac
  spec="$proj/$sdn/$t.md"
  basis="$({
    [ -f "$spec" ] && mage_jq -R -s -r 'include "mage"; planned_files[]' "$spec" 2>/dev/null
    [ -f "$proj/$adn/audit.jsonl" ] && jq -R -r --arg t "$t" '(try fromjson catch null)
      | select(. != null and .ticket == $t and .target != null and (.tool // "" | IN("Edit", "Write", "MultiEdit", "NotebookEdit"))) | .target' \
      "$proj/$adn/audit.jsonl" 2>/dev/null
  } | sort -u)"
  [ -n "$basis" ] || return 0
  seeds="$({
    printf '%s\n' "$basis"
    git -C "$proj" diff --name-only --diff-filter=ACMR "$ref" HEAD 2>/dev/null
    git -C "$proj" diff --cached --name-only --diff-filter=ACMR 2>/dev/null
  } | sort -u)"
  printf '%s\n' "$seeds"
  printf '%s\n' "$seeds" | while IFS= read -r f; do
    d="$(dirname "$f")"
    while [ "$d" != "." ] && [ "$d" != "/" ]; do
      if [ -f "$proj/$d/registration.php" ]; then echo "$d/"; break; fi
      d="$(dirname "$d")"
    done
  done | sort -u
}

# mage_split_files <want: 1 = part of the change, 0 = local only> proj base audit_dir_name [spec_dir_name]
mage_split_files() {
  local want="$1"; shift
  local all seeds
  all="$(mage_worktree_files "$@")"
  MAGE_REF="$(git -C "$1" merge-base "$2" HEAD 2>/dev/null)" || MAGE_REF=""
  [ -z "$MAGE_REF" ] && MAGE_REF="HEAD"
  [ -n "$all" ] || return 0
  seeds=""
  [ "${MAGE_CHANGE_SET:-ticket}" = "worktree" ] || seeds="$(mage_scope_seeds "$1" "$MAGE_REF" "$3" "${4:-specs}")"
  if [ -z "$seeds" ]; then [ "$want" = 1 ] && printf '%s\n' "$all"; return 0; fi
  awk -v want="$want" '
    FILENAME == ARGV[1] { if ($0 ~ /\/$/) roots[$0] = 1; else if ($0 != "") seed[$0] = 1; next }
    $0 == "" { next }
    { ok = ($0 in seed) ? 1 : 0
      if (!ok) for (r in roots) if (index($0, r) == 1) { ok = 1; break }
      if (ok == want) print }' <(printf '%s\n' "$seeds") <(printf '%s\n' "$all")
}

# the files of this change: what the gates check, the reviewers read and the fingerprint covers; sets MAGE_REF
mage_changed_files() { mage_split_files 1 "$@"; } # proj base audit_dir_name [spec_dir_name]
# working-tree files that are not part of this change: listed for the developer, never checked
mage_local_only_files() { mage_split_files 0 "$@"; }

# files deleted on the branch (renames count as delete + add, so the old path is checked too)
mage_deleted_files() { # proj base audit_dir_name [spec_dir_name]   (call after mage_changed_files, uses MAGE_REF)
  local proj="$1" adn="$3" sdn="${4:-specs}" ref
  ref="$(git -C "$proj" merge-base "$2" HEAD 2>/dev/null)" || ref="HEAD"
  git -C "$proj" diff --name-only --no-renames --diff-filter=D "$ref" 2>/dev/null | grep -v -e "^$adn/" -e "^$sdn/" | sort -u
}

# fingerprint of changed-file names + contents (detects stale gate evidence); a deleted file hashes as <missing>
mage_fingerprint() { # proj file...
  local proj="$1"; shift
  local f
  for f in "$@"; do printf '%s\0' "$f"; cat "$proj/$f" 2>/dev/null || printf '<missing>'; done | mage_sha256
}

# one fingerprint for the whole branch diff, shared by run-gates.sh, pr-preflight.sh and ticket.sh
mage_diff_fingerprint() { # proj base audit_dir_name spec_dir_name
  local all=() f
  while IFS= read -r f; do [ -n "$f" ] && all+=("$f"); done < <({ mage_changed_files "$@"; mage_deleted_files "$@"; } | sort -u)
  mage_fingerprint "$1" ${all[@]+"${all[@]}"}
}

# gate evidence usable for "testing done": exists, matches the current diff, not FAIL. Prints the problem, or nothing.
mage_gate_evidence_problem() { # proj eff tdir base [final: 1 = no gate may still be deferred to /mage:verify]
  local g fp
  [ -f "$3/gates.json" ] || { echo "no quality-gate evidence (run run-gates.sh)"; return; }
  g="$(cat "$3/gates.json")"
  fp="$(mage_diff_fingerprint "$1" "$4" "$(mage_audit_dir_name "$2")" "$(mage_spec_dir_name "$2")")"
  [ "$(jq -r .diff_fingerprint <<<"$g")" = "$fp" ] || { echo "quality-gate evidence is stale (code changed after the gates ran)"; return; }
  if [ "${5:-0}" = 1 ] && [ "$(jq -r '(.deferred // []) | length' <<<"$g")" != 0 ]; then
    echo "gates deferred to after review have not run: $(jq -r '.deferred | join(", ")' <<<"$g")"; return
  fi
  [ "$(jq -r .overall <<<"$g")" != "FAIL" ] || echo "quality gates FAILED: $(jq -r '[.results[] | select(.status == "FAIL" or (.required and (.status | IN("PASS","WARN","DEFERRED") | not))) | .gate] | join(", ")' <<<"$g")"
}

# ---------------------------------------------------------------- project-runtime checks (hook + gates share these)
# PHP lint runs in the project's runtime (runtime.exec_prefix) first, because the host PHP may be a different version.
# The host PHP is used only when there is no exec prefix, or the runtime is unreachable AND the host version matches
# platform.php_version. Sets LINT_STATUS (ok|syntax|norun), LINT_OUT, LINT_RUNTIME (globals read by the callers).
mage_mm() { printf '%s' "$1" | grep -oE '^[0-9]+\.[0-9]+' | head -1; }
mage_php_lint() { # proj eff relpath [no_prefix]
  local proj="$1" eff="$2" rel="$3" noprefix="${4:-0}" prefix want hostv out rc prefix_err=""
  prefix="$(mage_get "$eff" runtime.exec_prefix)"; [ "$noprefix" = 1 ] && prefix=""
  want="$(mage_mm "$(mage_get "$eff" platform.php_version)")"
  if [ -n "$prefix" ]; then
    out="$(cd "$proj" && eval "$prefix php -l $(printf '%q' "$rel")" 2>&1)"; rc=$?
    LINT_RUNTIME="project runtime: $prefix"
    if [ $rc -eq 0 ]; then LINT_STATUS=ok; LINT_OUT="$out"; return 0; fi
    if printf '%s' "$out" | grep -Eqi 'parse error|errors parsing|syntax error'; then LINT_STATUS=syntax; LINT_OUT="$out"; return 0; fi
    prefix_err="$(printf '%s' "$out" | head -3 | tr '\n' ' ')"
  fi
  if ! command -v php >/dev/null 2>&1; then
    LINT_STATUS=norun; LINT_RUNTIME="none"
    LINT_OUT="${prefix_err:+project runtime failed ($prefix_err); }no PHP on the host"; return 0
  fi
  hostv="$(php -r 'echo PHP_MAJOR_VERSION.".".PHP_MINOR_VERSION;' 2>/dev/null)"
  if [ -n "$want" ] && [ "$hostv" != "$want" ]; then
    LINT_STATUS=norun; LINT_RUNTIME="host PHP $hostv"
    LINT_OUT="${prefix_err:+project runtime failed ($prefix_err); }host PHP $hostv differs from the project's PHP $want, so its lint result would not be trustworthy"
    return 0
  fi
  out="$(cd "$proj" && php -l "$rel" 2>&1)"; rc=$?
  LINT_RUNTIME="host PHP $hostv${prefix_err:+ (project runtime unreachable)}"
  if [ $rc -eq 0 ]; then LINT_STATUS=ok; else LINT_STATUS=syntax; fi
  LINT_OUT="$out"
}

# XML well-formedness does not depend on the PHP version, so any available parser is fine:
# xmllint, else host PHP with the dom extension, else PHP in the project runtime. Sets XML_STATUS (ok|bad|norun), XML_OUT.
MAGE_XML_PHP='libxml_use_internal_errors(true); $d = new DOMDocument(); if (!$d->load($argv[1])) { foreach (libxml_get_errors() as $e) { echo trim($e->message), "\n"; } exit(1); }'
mage_xml_check() { # proj eff relpath
  local proj="$1" eff="$2" rel="$3" prefix out
  if command -v xmllint >/dev/null 2>&1; then
    if out="$(cd "$proj" && xmllint --noout "$rel" 2>&1)"; then XML_STATUS=ok; else XML_STATUS=bad; fi; XML_OUT="$out"; return 0
  fi
  if command -v php >/dev/null 2>&1 && php -r 'exit(extension_loaded("dom") ? 0 : 1);' >/dev/null 2>&1; then
    if out="$(cd "$proj" && php -r "$MAGE_XML_PHP" "$rel" 2>&1)"; then XML_STATUS=ok; else XML_STATUS=bad; fi; XML_OUT="$out"; return 0
  fi
  prefix="$(mage_get "$eff" runtime.exec_prefix)"
  if [ -n "$prefix" ] && (cd "$proj" && eval "$prefix php -r $(printf '%q' 'exit(extension_loaded("dom") ? 0 : 1);')") >/dev/null 2>&1; then
    if out="$(cd "$proj" && eval "$prefix php -r $(printf '%q' "$MAGE_XML_PHP") $(printf '%q' "$rel")" 2>&1)"; then XML_STATUS=ok; else XML_STATUS=bad; fi
    XML_OUT="$out"; return 0
  fi
  XML_STATUS=norun; XML_OUT="no XML parser available: install xmllint (libxml2), or PHP with the dom extension"
}

mage_now() { date +"%Y-%m-%dT%H:%M:%S%z"; }

# mage_timeout <seconds> <cmd...> - run with a time limit; exit 124 on timeout (like GNU timeout). Uses timeout/gtimeout,
# else perl (stock macOS has neither timeout binary), else runs without a limit.
MAGE_TIMEOUT_PERL='my $t = shift @ARGV; my $pid = fork(); if (!$pid) { exec @ARGV or exit 127; }
local $SIG{ALRM} = sub { kill "TERM", $pid; sleep 2; kill "KILL", $pid; exit 124; };
alarm $t; waitpid($pid, 0); exit(($? & 127) ? 128 + ($? & 127) : $? >> 8);'
mage_timeout() {
  local s="$1"; shift
  if command -v timeout >/dev/null 2>&1; then timeout "$s" "$@"
  elif command -v gtimeout >/dev/null 2>&1; then gtimeout "$s" "$@"
  elif command -v perl >/dev/null 2>&1; then perl -e "$MAGE_TIMEOUT_PERL" "$s" "$@"
  else "$@"; fi
}

# git host of the "origin" remote: github | gitlab | bitbucket | azure-devops | "" (unknown / no remote)
mage_git_host() { # proj
  local u; u="$(git -C "$1" remote get-url origin 2>/dev/null)"
  case "$u" in
    *github*) echo github ;; *gitlab*) echo gitlab ;; *bitbucket*) echo bitbucket ;;
    *dev.azure.com*|*visualstudio.com*) echo azure-devops ;; *) echo "" ;;
  esac
}
# GitHub CLI: ok | logged-out | missing  (no network call: only checks that a token is stored)
mage_gh_state() {
  command -v gh >/dev/null 2>&1 || { echo missing; return; }
  if gh auth token >/dev/null 2>&1; then echo ok; else echo logged-out; fi
}
