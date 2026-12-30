#!/usr/bin/env bash
# classify-risk.sh - deterministic risk classification (no AI).
# Effective plan risk = max(declared in the spec's Technical plan, computed from the files it lists); the actual diff is
# classified again at PR preflight so an under-declared plan is caught before the PR.
#
#   classify-risk.sh plan <specs/KEY.md> [--json]     (reads the "Technical plan" section)
#   classify-risk.sh diff [--base REF] [--json]

# shellcheck source=lib/common.sh
. "$(dirname "$0")/lib/common.sh"
mage_require_deps

MODE="${1:-}"; shift || true
FILE=""; BASE=""; AS_JSON=0
while [ $# -gt 0 ]; do
  case "$1" in --json) AS_JSON=1; shift ;; --base) BASE="$2"; shift 2 ;; *) FILE="$1"; shift ;; esac
done
PROJ="$(mage_project_dir)"
EFF="$(mage_eff "$PROJ")"
mage_scope_init "$EFF"

case "$MODE" in
  plan)
    [ -f "$FILE" ] || { echo "plan file not found: $FILE" >&2; exit 1; }
    TXT="$(mage_plan_text "$FILE")"
    [ -n "$TXT" ] || { echo "no Technical plan written yet in $FILE" >&2; exit 1; }
    R="$(mage_jq -n -c --arg t "$TXT" --argjson eff "$EFF" 'include "mage"; $t | classify_plan($eff)')" ;;
  diff)
    BASE="$(mage_base_branch "$PROJ" "$EFF" "$BASE")"
    FILES="$({ mage_changed_files "$PROJ" "$BASE" "$(mage_audit_dir_name "$EFF")" "$(mage_spec_dir_name "$EFF")"
               mage_deleted_files "$PROJ" "$BASE" "$(mage_audit_dir_name "$EFF")" "$(mage_spec_dir_name "$EFF")"; } | jq -R . | jq -s -c 'map(select(length > 0)) | unique')"
    R="$(mage_jq -n -c --argjson f "$FILES" --argjson eff "$EFF" 'include "mage"; classify_files($f; $eff) + {files: $f}')" ;;
  *) echo "usage: classify-risk.sh plan <file> [--json] | diff [--base REF] [--json]" >&2; exit 1 ;;
esac

if [ $AS_JSON -eq 1 ]; then jq . <<<"$R"
else jq -r '"Risk: \(.risk | ascii_upcase)", (.reasons[] | "  - \(.)")' <<<"$R"; fi
