#!/usr/bin/env bash
# test-readiness.sh - is this machine ready to run the gates? (no AI, read-only, fails fast)
#
# Run by /mage:test and /mage:verify BEFORE the test agent starts. A phase that finds the environment broken stops and
# tells the developer what to start or install; it never repairs the environment itself (that is not testing, it is not
# reproducible, and on a real ticket it cost more time than the tests).
#
#   test-readiness.sh [--tier fast|full] [--json]      exit 0 = READY, 1 = NOT READY
#
# Checks, from the project's own configuration (nothing is hard-coded to one runtime or framework):
#   runtime   runtime.exec_prefix answers (Warden, DDEV, docker compose, ...)
#   tools     the tool of every configured gate command in this tier is installed (waived gates are skipped). A missing
#             tool is a WARNING: its gate reports ERROR within seconds and the gap is disclosed, as it always was.
#   database  the integration gate has its test database config            (full tier)
#   store     testing.browser.base_url answers                             (full tier, when a browser gate is configured)
#   browser   the browser test project has its dependencies installed      (full tier)
# FAIL (stops the phase) is for what would otherwise be repaired by hand or waste a long run: runtime, store, test
# database, browser dependencies. A check that cannot be made (no curl) is a warning, never a silent pass.

# shellcheck source=lib/common.sh
. "$(dirname "$0")/lib/common.sh"
mage_require_deps

TIER=full; AS_JSON=0
while [ $# -gt 0 ]; do case "$1" in --tier) TIER="$2"; shift 2 ;; --json) AS_JSON=1; shift ;; *) shift ;; esac; done
case "$TIER" in fast|full) ;; *) echo "test-readiness.sh: --tier must be fast or full" >&2; exit 2 ;; esac

PROJ="$(mage_project_dir)"
EFF="$(mage_eff "$PROJ")"
PREFIX="$(mage_get "$EFF" runtime.exec_prefix)"
START="$(mage_get "$EFF" runtime.start_command)"
cd "$PROJ" || exit 1

OUT="[]"
add() { # level(ok|warn|fail) check message fix
  OUT="$(jq -c --arg l "$1" --arg c "$2" --arg m "$3" --arg f "${4:-}" '. + [{level: $l, check: $c, message: $m, fix: $f}]' <<<"$OUT")"
}

# ---- runtime
RUNTIME_OK=1
if [ -n "$PREFIX" ]; then
  if mage_timeout 30 bash -c "$PREFIX true" >/dev/null 2>&1; then add ok runtime "\`$PREFIX\` answers"
  else
    RUNTIME_OK=0
    add fail runtime "the project runtime does not answer (\`$PREFIX true\` failed)" "${START:+start it: $START}"
  fi
else add ok runtime "commands run on the host (no runtime.exec_prefix)"; fi

# ---- tools of the configured gates in this tier (a gate with a valid waiver is the tech lead's disclosed gap: skipped)
GATES="$(mage_jq -c --arg tier "$TIER" --arg today "$(date +%Y-%m-%d)" 'include "mage"; . as $eff
  | (.quality_gates.slow_gates // ["integration", "api_rest", "api_graphql", "frontend"]) as $slow
  | [ (.testing.commands // {}) | to_entries[] | select(.value != null and .value != "")
      | .key as $k
      | select($tier == "full" or (($slow | index([$k])) == null))
      | select(active_waiver($k; $eff; $today) == null)
      | {gate: .key, cmd: .value} ]' <<<"$EFF")"
N="$(jq 'length' <<<"$GATES")"; i=0
while [ "$i" -lt "$N" ]; do
  G="$(jq -r --argjson i "$i" '.[$i].gate' <<<"$GATES")"; C="$(jq -r --argjson i "$i" '.[$i].cmd' <<<"$GATES")"
  i=$((i + 1))
  C="$(printf '%s' "$C" | sed 's#^cd  *[^ ;&]* *&& *##')"          # "cd dev/tests/integration && ../../../vendor/bin/phpunit"
  FIRST="${C%% *}"; FIRST="$(printf '%s' "$FIRST" | sed 's#^\(\.\./\)*##')"
  case "$FIRST" in
    vendor/bin/*|bin/magento)
      if [ -e "$PROJ/$FIRST" ]; then add ok "tool:$G" "$FIRST is installed"
      else add warn "tool:$G" "$FIRST is missing: the $G gate will report ERROR (not executed)" "composer install (with dev packages), or a waiver from the tech lead"; fi ;;
    *=*|"") : ;;                                                      # VAR=value prefix: nothing to look up
    *)
      case "$C" in
        php\ *) [ -n "$PREFIX" ] && continue ;;                        # runs inside the runtime, checked above
      esac
      if command -v "$FIRST" >/dev/null 2>&1; then add ok "tool:$G" "$FIRST is on the PATH"
      else add warn "tool:$G" "\`$FIRST\` is not on the PATH: the $G gate will report ERROR (not executed)" "install it, or correct testing.commands.$G"; fi ;;
  esac
done

if [ "$TIER" = full ]; then
  has_gate() { jq -e --arg g "$1" 'any(.[]; .gate == $g)' <<<"$GATES" >/dev/null; }
  # ---- integration test database
  if has_gate integration; then
    if [ -f dev/tests/integration/etc/install-config-mysql.php ]; then add ok database "integration test database config is present"
    else add fail database "dev/tests/integration/etc/install-config-mysql.php is missing, so integration tests cannot run" \
      "create it from install-config-mysql.php.dist with a dedicated test database (never the dev database)"; fi
  fi
  # ---- storefront for browser tests
  if has_gate frontend && [ "$(mage_get "$EFF" testing.browser.framework)" != "none" ]; then
    URL="$(mage_get "$EFF" testing.browser.base_url)"
    if [ -z "$URL" ]; then
      add fail store "testing.browser.base_url is not configured, so browser tests have no store to run against" "set it with /mage:onboard"
    elif ! command -v curl >/dev/null 2>&1; then
      add warn store "curl is not installed, so $URL could not be checked"
    else
      CODE="$(curl -k -s -o /dev/null -L --max-time 20 -w '%{http_code}' "$URL" 2>/dev/null)"
      case "$CODE" in
        2*|3*|401|403) add ok store "$URL answers (HTTP $CODE)" ;;
        000|"") add fail store "$URL does not answer (no connection). Browser tests need the local store" \
                  "${START:+start the environment: $START; }then open $URL in a browser to confirm" ;;
        *) add fail store "$URL answers with HTTP $CODE. Browser tests need a working storefront" "fix the local store first (the response is an error page)" ;;
      esac
    fi
    TD="$(mage_get "$EFF" testing.browser.test_dir)"
    PKG=""; [ -n "$TD" ] && [ -f "$TD/package.json" ] && PKG="$TD"; [ -z "$PKG" ] && [ -f package.json ] && PKG="."
    if [ -n "$PKG" ] && [ ! -d "$PKG/node_modules" ]; then
      add fail browser "$PKG/node_modules is missing, so the browser tests cannot start" "npm install in $PKG (asks for confirmation)"
    fi
  fi
  FX="$(mage_get "$EFF" testing.fixtures.setup)"
  [ -n "$FX" ] && add ok fixtures "test data comes from the project's fixture command: $FX"
fi
[ $RUNTIME_OK -eq 1 ] || add warn runtime "tool and lint checks inside the runtime could not be made while it is down"

RESULT="$(jq -c --arg tier "$TIER" '{tier: $tier, ready: (any(.[]; .level == "fail") | not), checks: .}' <<<"$OUT")"
if [ $AS_JSON -eq 1 ]; then jq . <<<"$RESULT"
else
  jq -r '"Test environment (\(.tier) tier): \(if .ready then "READY" else "NOT READY" end)",
         (.checks[] | "  \({"ok": "ok  ", "warn": "WARN", "fail": "FAIL"}[.level]) \(.check): \(.message)\(if .fix != "" and .level != "ok" then "\n       fix: " + .fix else "" end)"),
         (if .ready and any(.checks[]; .level == "warn") then "Warnings do not stop the phase; report them at the checkpoint." else empty end),
         (if .ready then empty else "Do not repair the environment from this phase. Tell the developer what failed and stop." end)' <<<"$RESULT"
fi
[ "$(jq -r .ready <<<"$RESULT")" = "true" ]
