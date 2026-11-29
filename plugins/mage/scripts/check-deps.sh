#!/usr/bin/env bash
# check-deps.sh - verify the developer machine can run the workflow scripts. No Python/Node/PHP runtime required.
#   Required: bash 3.2+, jq 1.6+, git.   Optional: php (lint; else via exec prefix), xmllint, timeout/gtimeout.

ok=0
say() { printf '  %-8s %-10s %s\n' "$1" "$2" "$3"; }
echo "Magento AI workflow - dependency check"
say bash "${BASH_VERSION%%(*}" "required (3.2+)"
if command -v jq >/dev/null 2>&1 && jq -n '"x" | test("x")' >/dev/null 2>&1; then
  v="$(jq --version)"; case "$v" in jq-1.[0-5]|jq-1.[0-5].*) say jq "$v" "TOO OLD - need 1.6+"; ok=1 ;; *) say jq "$v" "required - OK" ;; esac
else
  say jq missing "REQUIRED. macOS: brew install jq (preinstalled on macOS 15+) | Debian/Ubuntu: sudo apt-get install jq | Fedora: sudo dnf install jq | Windows (Git Bash): winget install jqlang.jq"
  ok=1
fi
if command -v git >/dev/null 2>&1; then say git "$(git --version | awk '{print $3}')" "required - OK"; else say git missing "REQUIRED"; ok=1; fi
if command -v php >/dev/null 2>&1; then say php "$(php -r 'echo PHP_VERSION;')" "optional - used for php -l"; else say php "-" "optional - PHP lint will use the project's exec prefix (e.g. warden/ddev)"; fi
command -v xmllint >/dev/null 2>&1 && say xmllint yes "optional - XML checks" || say xmllint "-" "optional - XML checks fall back to php or are skipped"
{ command -v timeout >/dev/null 2>&1 || command -v gtimeout >/dev/null 2>&1; } && say timeout yes "optional" || say timeout "-" "optional - long gates run without a time limit (macOS: brew install coreutils)"
[ $ok -eq 0 ] && echo "All required dependencies are present." || echo "Missing required dependencies - install them and re-run."
exit $ok
