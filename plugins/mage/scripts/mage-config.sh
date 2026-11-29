#!/usr/bin/env bash
# mage-config.sh - resolve, validate and summarise the effective workflow configuration.
#
#   mage-config.sh resolve  [--project DIR]          effective config + issues (JSON)
#   mage-config.sh validate [--project DIR] [--json] exit 1 on any error
#   mage-config.sh summary  [--project DIR]          markdown for session context
#   mage-config.sh get PATH [--project DIR]          one value, e.g. testing.commands.unit

# shellcheck source=lib/common.sh
. "$(dirname "$0")/lib/common.sh"
mage_require_deps

CMD="${1:-}"; shift || true
PROJECT=""; AS_JSON=0; KEY=""
while [ $# -gt 0 ]; do
  case "$1" in
    --project) PROJECT="$2"; shift 2 ;;
    --json) AS_JSON=1; shift ;;
    *) KEY="$1"; shift ;;
  esac
done
PROJ="$(mage_project_dir "$PROJECT")"
[ -n "$PROJECT" ] && PROJ="$(cd "$PROJECT" && pwd)"

case "$CMD" in
  resolve)
    mage_resolve "$PROJ" | jq '.effective + {_meta: (.effective._meta + {issues: .issues})}' ;;

  validate)
    R="$(mage_resolve "$PROJ")" || { echo "[ERROR] could not resolve configuration"; exit 1; }
    if [ $AS_JSON -eq 1 ]; then
      jq '{ok: ([.issues[] | select(.level == "error")] | length == 0), issues: .issues}' <<<"$R"
    else
      jq -r 'if (.issues | length) == 0 then "OK: configuration is valid and compliant with company policy." else empty end,
             (.issues[] | "[\(.level | ascii_upcase)] \(.source):\(.path) - \(.message)"),
             "", "\([.issues[] | select(.level == "error")] | length) error(s), \([.issues[] | select(.level != "error")] | length) warning(s). Layers: \(.effective._meta.layers | join(", "))"' <<<"$R"
    fi
    jq -e '[.issues[] | select(.level == "error")] | length == 0' <<<"$R" >/dev/null || exit 1 ;;

  get)
    mage_get "$(mage_eff "$PROJ")" "$KEY" ;;

  summary)
    R="$(mage_resolve "$PROJ" 2>/dev/null)"
    if [ -z "$R" ]; then echo "Magento workflow: configuration could not be loaded. Company defaults apply."; exit 0; fi
    jq -r --arg scripts "$MAGE_SCRIPTS" '
      .effective as $e
      | def f: if . == null or . == "" or . == [] then "-" elif type == "array" then join(", ") else tostring end;
      [ "## Magento AI workflow - effective project configuration",
        "- Workflow version: \($e._meta.plugin_version) | layers: \($e._meta.layers | join(", "))",
        "- Workflow scripts (bash): \($scripts)",
        "- Project: \($e.project.name | f) (client: \($e.project.client | f))",
        "- Platform: \($e.platform.edition | f) \($e.platform.magento_version | f), PHP \($e.platform.php_version | f), frontend \($e.platform.frontend | f)",
        "- Infra: search \($e.platform.search | f), cache \($e.platform.cache | f), queue \($e.platform.queue | f), deploy \($e.deployment.target | f)",
        "- Command prefix for PHP/Magento CLI: " + (if ($e.runtime.exec_prefix // "") == "" then "none (run natively on the host)" else "`\($e.runtime.exec_prefix)`" end),
        "- Custom code: \($e.code.custom_module_paths | f) (vendor namespaces: \($e.code.vendor_namespaces | f))",
        "- Ticketing: \($e.ticketing.system | f) (key pattern \($e.ticketing.key_pattern | f))",
        ( ($e.testing.commands // {}) | to_entries | map(select(.value != null)) |
          if length == 0 then "- Test/QA commands: none configured - run scripts/discover-project.sh (testing section)"
          else "- Test/QA commands: " + (map("\(.key)=`\(.value)`") | join("; ")) end ),
        "- Disabled optional phases: \([($e.stages // {}) | to_entries[] | select(.value.enabled == false) | .key] | f)",
        "- Phases run only from typed /mage: commands: \(if $e.workflow.enforce_phase_commands == false then "not enforced" else "enforced" end); running /mage:implement approves and locks the spec",
        "- Review blocks on severity: \($e.review.block_on_severity | f); security review: \($e.review.security_review | f)",
        "- Required quality gates: \($e.quality_gates.required | f)",
        "- Protected branches: \($e.git.protected_branches | f); branch pattern `\($e.git.branch_pattern | f)`",
        "- Web access policy: \($e.data_policy.web_access | f)" ]
      + (if ($e.compliance // []) | length > 0 then ["- Compliance: \($e.compliance | f)"] else [] end)
      + (if ($e.business_rules // []) | length > 0 then ["- Business rules:"] + [$e.business_rules[0:15][] | "  - \(.)"] else [] end)
      + (if ($e.extensions.review_rules // []) | length > 0 then ["- Project review rules (read during review): \($e.extensions.review_rules | f)"] else [] end)
      + (if (.issues | length) > 0 then
           ["- Config issues: \([.issues[] | select(.level == "error")] | length) error(s), \([.issues[] | select(.level != "error")] | length) warning(s) - run `bash \($scripts)/mage-config.sh validate`"]
           + [.issues[0:5][] | "  - [\(.level | ascii_upcase)] \(.source):\(.path) - \(.message)"]
         else [] end)
      | .[]' <<<"$R" ;;

  *) echo "usage: mage-config.sh resolve|validate|summary|get PATH [--project DIR] [--json]" >&2; exit 1 ;;
esac
