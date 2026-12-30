# mage.jq - all decision logic of the Magento AI workflow, as data + pure functions.
#
# Used by the bash scripts via:  jq -L "$MAGE_LIB" 'include "mage"; ...'
# Requires jq >= 1.6 (with its standard Oniguruma regex engine).
# Keeping the logic here (instead of in shell) makes it portable across macOS (bash 3.2),
# Linux and Git Bash on Windows, and testable without any language runtime besides jq.

# ============================================================================ helpers

def p($s): $s | split(".");
def gp($o; $s): $o | getpath(p($s));
def issue($level; $path; $msg; $src): {level: $level, path: $path, message: $msg, source: $src};

# glob -> anchored regex.  '**/' = zero or more dirs, '**' = anything, '*' = within one segment, '?' = one char
def glob_re:
  explode as $c | ($c | length) as $n
  | {i: 0, out: ""}
  | until(.i >= $n;
      ([$c[.i]] | implode) as $ch
      | if $ch == "*" then
          if (.i + 1 < $n) and (([$c[.i + 1]] | implode) == "*") then
            if (.i + 2 < $n) and (([$c[.i + 2]] | implode) == "/") then .out += "(?:.*/)?" | .i += 3
            else .out += ".*" | .i += 2 end
          else .out += "[^/]*" | .i += 1 end
        elif $ch == "?" then .out += "[^/]" | .i += 1
        elif ("\\.+^$()[]{}|" | index($ch)) != null then .out += "\\" + $ch | .i += 1
        else .out += $ch | .i += 1 end)
  | "^" + .out + "$";

def norm_path: gsub("\\\\"; "/") | sub("^(\\./)+"; "");
def glob_match($g): (norm_path) as $x | $x | test($g | glob_re);
def first_glob($globs): . as $path | first(($globs // [])[] | select(. as $g | $path | glob_match($g))) // null;

def vt: [scan("[0-9]+") | tonumber] + [0, 0, 0] | .[0:3];
def version_satisfies($c):
  vt as $v
  | if ($c == null) or ($c == "") or ($c == "*") then true
    elif ($c | startswith("^")) then ($c[1:] | vt) as $b
      | (if $b[0] > 0 then [$b[0] + 1, 0, 0] else [0, $b[1] + 1, 0] end) as $u | ($b <= $v and $v < $u)
    elif ($c | startswith("~")) then ($c[1:] | vt) as $b | ($b <= $v and $v < [$b[0], $b[1] + 1, 0])
    elif ($c | startswith(">=")) then $v >= ($c[2:] | vt)
    else $v == ($c | vt) end;

# ============================================================================ configuration

def known_top: ["$schema","schema_version","workflow_version","policy","project","platform","runtime","code","modules",
  "integrations","apis","testing","ci","deployment","ticketing","business_rules","compliance","stages","workflow","risk",
  "review","quality_gates","safety","git","data_policy","audit","docs","extensions","developer","spec"];

def enums: {
  "platform.edition": ["magento-open-source","adobe-commerce","adobe-commerce-cloud","mage-os"],
  "platform.frontend": ["luma","hyva","pwa-studio","headless","custom","mixed"],
  "ticketing.system": ["jira","github","gitlab","azure-devops","linear","manual"],
  "review.security_review": ["always","on_risk"],
  "data_policy.web_access": ["allow","ask","deny"],
  "git.commit_convention": ["conventional","ticket-prefix","free"],
  "workflow.change_set": ["ticket","worktree"],
  "spec.detail": ["auto","full"]
};

def check_layer($layer; $src):
  [ ($layer | keys[]) as $k | select((known_top | index([$k]) | not) and ($k | startswith("_") | not) and $k != "approvals")
    | issue("warning"; $k; "unknown top-level key (typo?)"; $src) ]
  + (if ($layer | has("approvals")) then
       [issue("warning"; "approvals"; "removed in mage 1.5: there is no separate approval step any more; the developer approves the spec by running /mage:implement. Delete this key"; $src)]
     else [] end)
  + [ enums | to_entries[] | . as $e | gp($layer; $e.key) as $v
      | select($v != null and (($e.value | any(. == $v)) | not))
      | issue("error"; $e.key; "\($v | tojson) is not one of \($e.value | tojson)"; $src) ];

def apply_layer($eff; $layer; $company; $src):
  if $layer == null then {eff: $eff, issues: []} else
  ($company.policy) as $pol
  | (if $src == "local" then
      { l: ($layer | with_entries(select((.key as $k | $pol.local_allowed_keys | index([$k])) or (.key | startswith("_")) or .key == "$schema"))),
        i: [ $layer | keys[] | . as $k | select(($pol.local_allowed_keys | index([$k]) | not) and ($k | startswith("_") | not) and $k != "$schema")
             | issue("error"; $k; "local config may only set \($pol.local_allowed_keys | tojson); ignored"; $src) ] }
     else {l: $layer, i: []} end) as $a
  | (if ($a.l | has("policy")) then [issue("error"; "policy"; "policy can only be defined by company defaults; ignored"; $src)] else [] end) as $pi
  | ($a.l | del(.policy)) as $L
  | {m: ($eff * $L), i: []}
  | reduce ($pol.locked // [])[] as $path (.;
      gp($company; $path) as $want | gp($L; $path) as $got
      | if $got != null and $got != $want then
          .m |= setpath(p($path); $want)
          | .i += [issue("error"; $path; "locked by company policy (company value: \($want | tojson)); override rejected"; $src)]
        else . end)
  | reduce ($pol.superset // [])[] as $path (.;
      (gp($eff; $path) // []) as $base | gp($L; $path) as $got
      | if $got == null then .
        elif ($got | type) != "array" then .m |= setpath(p($path); $base) | .i += [issue("error"; $path; "must be a list"; $src)]
        else [ $base[] | . as $x | select(($got | any(. == $x)) | not) ] as $removed
          | .m |= setpath(p($path); $base + [ $got[] | . as $x | select(($base | any(. == $x)) | not) ])
          | if ($removed | length) > 0 then .i += [issue("warning"; $path; "cannot remove company items \($removed | tojson); they were kept"; $src)] else . end
        end)
  | reduce ($pol.max // [])[] as $path (.;
      gp($eff; $path) as $base | gp($L; $path) as $got
      | if $got == null or $base == null then .
        elif (($got | type) != "number") or ($got > $base) then
          .m |= setpath(p($path); $base) | .i += [issue("error"; $path; "may only be lowered (company max \($base)); override rejected"; $src)]
        else . end)
  | {eff: .m, issues: ($a.i + $pi + check_layer($L; $src) + .i)}
  end;

# ---- project phase add-ons (.claude/mage/phases/<phase>.md) and per-phase project skills (extensions.phase_skills)
# Names are the phase commands. Add-ons and phase skills only ADD steps inside a company phase; they run before the phase is
# marked done, so the phase grant, the spec lock and the evidence checks still apply to everything they do.
def addon_phases: ["spec", "implement", "test", "review", "verify", "pr", "docs"];
def company_skill_names: ["spec", "implement", "test", "review", "verify", "pr", "docs", "onboard", "status"];

# $f.project_skills: skills with .claude/skills/<name>/SKILL.md; $f.phase_addons: basenames of .claude/mage/phases/*.md
def phase_extension_checks($eff; $f):
  (gp($eff; "extensions.phase_skills") // {}) as $ps
  | (if ($ps | type) != "object" then
       [issue("error"; "extensions.phase_skills"; "must be an object: phase -> list of project skill names"; "project")]
     else [ $ps | to_entries[] | . as $e | "extensions.phase_skills.\($e.key)" as $path
       | if (addon_phases | index([$e.key])) == null then
           issue("error"; $path; "unknown phase '\($e.key)'; expected one of \(addon_phases | join(", "))"; "project")
         elif ($e.value | type) != "array" then issue("error"; $path; "must be a list of project skill names"; "project")
         else $e.value[] | tostring as $s
           | if (company_skill_names | index([$s])) != null then
               issue("error"; $path; "'\($s)' is a company skill name; a project phase skill needs its own name"; "project")
             elif (($f.project_skills // []) | index([$s])) == null then
               issue("error"; $path; "skill '\($s)' not found: .claude/skills/\($s)/SKILL.md is missing"; "project")
             else empty end
         end ] end)
  + [ ($f.phase_addons // [])[] as $n | select($n != "README" and (addon_phases | index([$n])) == null)
      | issue("warning"; ".claude/mage/phases/\($n).md"; "not a known phase (\(addon_phases | join(", "))); this file is never read"; "project") ];

# -> [{phase, addon: path|null, skills: [...]}] for the phases that have project steps
def project_phase_steps($eff; $addons):
  (gp($eff; "extensions.phase_skills") // {}) as $ps
  | [ addon_phases[] as $p
      | {phase: $p,
         addon: (if ($addons | index([$p])) != null then ".claude/mage/phases/\($p).md" else null end),
         skills: (if ($ps | type) == "object" and ($ps[$p] | type) == "array" then $ps[$p] else [] end)}
      | select(.addon != null or (.skills | length) > 0) ];

def phase_steps_text: (if .addon != null then ["add-on \(.addon)"] else [] end) + (if (.skills | length) > 0 then ["skills \(.skills | join(", "))"] else [] end) | join("; ");

# $facts: filesystem facts gathered by mage-config.sh (agents, skills, .mcp.json, settings.json, missing files)
def project_checks($eff; $facts):
  ($facts // {}) as $f
  | [ ($f.project_agents // [])[] | . as $a
      | if ($f.company_agents // [] | index([$a.name])) then
          issue("error"; ".claude/agents/\($a.file)"; "project agent '\($a.name)' shadows a company agent; rename it and put project guidance in CLAUDE.md or extensions.review_rules"; "project")
        elif ((gp($eff; "extensions.agents") // []) | index([$a.name]) | not) then
          issue("warning"; ".claude/agents/\($a.file)"; "project agent '\($a.name)' not declared in extensions.agents"; "project")
        else empty end ]
  + [ ($f.project_skills // [])[] | . as $s | select($f.company_skills // [] | index([$s]))
      | issue("warning"; ".claude/skills/\($s)"; "project skill '/\($s)' has the same name as company skill '/mage:\($s)'; prefer a distinct name"; "project") ]
  + [ ($f.missing_review_rules // [])[] | issue("warning"; "extensions.review_rules"; "file not found: \(.)"; "project") ]
  + [ (gp($eff; "quality_gates.exceptions") // [])[] | . as $x
      | if ([$x.gate, $x.reason, $x.approved_by, $x.expires] | any(. == null or . == "")) then
          issue("error"; "quality_gates.exceptions"; "waiver \($x | tojson) needs gate, reason, approved_by and expires"; "project")
        elif ($x.expires | test("^[0-9]{4}-[0-9]{2}-[0-9]{2}$") | not) then
          issue("error"; "quality_gates.exceptions"; "waiver for \($x.gate): expires must be YYYY-MM-DD"; "project")
        elif $x.expires < (now | strftime("%Y-%m-%d")) then
          issue("warning"; "quality_gates.exceptions"; "waiver for \($x.gate) expired on \($x.expires); the gate is required again"; "project")
        elif $x.expires > (now + 180 * 86400 | strftime("%Y-%m-%d")) then
          issue("warning"; "quality_gates.exceptions"; "waiver for \($x.gate) runs past 180 days (\($x.expires)); keep waivers short and re-justify them"; "project")
        else empty end ]
  + [ ($f.mcp_servers // [])[] | . as $m | select((gp($eff; "data_policy.allowed_mcp_servers") // []) | index([$m]) | not)
      | issue("error"; ".mcp.json"; "MCP server '\($m)' is not in data_policy.allowed_mcp_servers"; "project") ]
  + ( ($f.settings // null) as $s
      | if $s == null then [] else
          (if gp($eff; "data_policy.web_access") == "deny"
              and ((($s.permissions.deny // []) | index(["WebFetch"])) == null or (($s.permissions.deny // []) | index(["WebSearch"])) == null)
           then [issue("error"; "data_policy.web_access"; "is 'deny' but .claude/settings.json does not deny WebFetch and WebSearch"; "project")] else [] end)
          + (if (($s.enabledPlugins // {}) | to_entries | any(.key | startswith("mage@"))) then []
             else [issue("warning"; ".claude/settings.json"; "mage plugin is not enabled for this project (enabledPlugins)"; "project")] end)
        end )
  + phase_extension_checks($eff; $f);

def resolve($company; $project; $local; $version; $facts):
  apply_layer($company; $project; $company; "project") as $r1
  | apply_layer($r1.eff; $local; $company; "local") as $r2
  | ($r2.eff + {_meta: {plugin_version: $version,
                        layers: (["company"] + (if $project != null then ["project"] else [] end) + (if $local != null then ["local"] else [] end))}}) as $eff
  | { effective: $eff,
      issues: ($r1.issues + $r2.issues
        + (if $project == null then [issue("warning"; "-"; "no project config found; run /mage:onboard to generate one"; "project")]
           elif ($project.workflow_version != null and $version != null and (($version | version_satisfies($project.workflow_version)) | not))
           then [issue("warning"; "workflow_version"; "project expects \($project.workflow_version) but installed workflow is \($version); review CHANGELOG"; "project")]
           else [] end)
        + (if $project != null then project_checks($eff; $facts) else [] end)) };

# precedence: --base flag > MAGE_BASE_BRANCH > the ticket's spec > developer local > project > origin/main
def base_branch($eff; $explicit; $env; $spec):
  [$explicit, $env, $spec, gp($eff; "developer.base_branch"), gp($eff; "git.base_branch"), "origin/main"]
  | map(select(. != null and . != "")) | first;
def base_branch($eff; $explicit; $env): base_branch($eff; $explicit; $env; null);

# ============================================================================ spec file (specs/<TICKET>.md)
# The spec is the ticket's source of truth and is committed with the branch. Its state block is the workflow
# state model: one row per phase, written only by ticket.sh. Everything below works on the spec's raw text.

def phase_list: ["spec", "implementation", "testing", "review", "verify", "pr", "docs"];
def phase_cmd: {"implementation": "implement", "testing": "test"}[.] // .;
def phase_on($eff): gp($eff; "stages.\(.).enabled") != false;
def state_rx: "<!-- mage:state:start[^\\n]*-->\\n(?<b>[\\s\\S]*?)<!-- mage:state:end -->";

# text -> {phase: {status, at, note}}  (phases not in the table are "pending")
def spec_stages:
  ((capture(state_rx).b) // "")
  | [ split("\n")[] | select(startswith("|")) | split("|") | map(gsub("^\\s+|\\s+$"; "")) | select(length >= 5)
      | {p: .[1], s: .[2], at: .[3], note: .[4]}
      | . as $r | select((phase_list | index([$r.p])) != null and $r.s != "disabled" and $r.s != "") ]
  | reduce .[] as $r ({}; .[$r.p] = {status: $r.s, at: $r.at, note: $r.note});

def next_phase($stages; $eff):
  first(phase_list[] | select(phase_on($eff)) | select((($stages[.].status // "pending") | IN("done", "skipped")) | not)) // null;

def render_state($ticket; $stages; $eff):
  "<!-- mage:state:start - written by ticket.sh; do not edit by hand -->\n| Phase | Status | Updated | Note |\n|---|---|---|---|\n"
  + ([ phase_list[] | . as $p | ($stages[$p] // {}) as $s
       | "| \($p) | \(if ($p | phase_on($eff)) then ($s.status // "pending") else "disabled" end) | \($s.at // "") | \(($s.note // "") | gsub("[|\\n]"; "/")) |" ]
     | join("\n"))
  + "\n\n**Next:** "
  + (next_phase($stages; $eff) as $n | if $n == null then "all phases complete" else "`/mage:\($n | phase_cmd) \($ticket)`" end)
  + "\n<!-- mage:state:end -->";

# $stages -> $stages with $ph set; later phases that were done become stale
def set_stage($ph; $st; $note; $now):
  (phase_list | index($ph)) as $i
  | .[$ph] = {status: $st, at: $now, note: $note}
  | reduce phase_list[$i + 1:][] as $l (.;
      if .[$l].status == "done" then .[$l] = {status: "stale", at: $now, note: "re-run needed: \($ph) changed"} else . end);

# text -> text with the state block replaced (or inserted under the title line)
def spec_with_state($block):
  if test(state_rx) then sub(state_rx; $block)
  else (capture("^(?<h>[^\\n]*\\n?)(?<r>[\\s\\S]*)$")) as $m | $m.h + "\n" + $block + "\n" + $m.r end;

def spec_append_log($line):
  sub("\\s+\\z"; "") + (if test("(?m)^## Progress log") then "\n" else "\n\n## Progress log\n" end) + $line + "\n";

def spec_base_branch: (capture("(?m)^- Base branch: `?(?<b>[^`\\s]+)").b) // null;

# The approved part of the spec: the "Technical plan" section. Checkbox ticks are normalised so that ticking off
# implementation steps does not void an approval. null while the section still carries the not-written marker.
def plan_section:
  (capture("(?m)^(?<s>## [^\\n]*[Tt]echnical [Pp]lan[^\\n]*\\n[\\s\\S]*?)(?=^## |\\z)").s) // null
  | if . == null or test("<!-- mage:plan-not-written -->") then null
    else gsub("(?m)^(?<a>\\s*[-*] )\\[[xX]\\]"; "\(.a)[ ]") | sub("\\s+\\z"; "") + "\n" end;

# The part of the spec that /mage:implement locks: everything except the state block, the Pending section, the QA
# handoff and the Progress log (later phases write those legitimately). Checkbox ticks are normalised so ticking off
# implementation steps does not count as a change. Any other edit after /mage:implement started stops the flow.
def spec_locked_text:
  sub(state_rx; "")
  | sub("(?m)^## (?:5\\.|6\\.|Pending|QA handoff|Progress log)[\\s\\S]*\\z"; "")
  | gsub("(?m)^(?<a>\\s*[-*] )\\[[xX]\\]"; "\(.a)[ ]")
  | gsub("[ \\t]+\n"; "\n") | sub("\\s+\\z"; "") + "\n";

# Acceptance criteria ids from section 1 ("- AC1: ...", "- AC-2 (negative): ..."). Placeholders like "AC-N" are ignored.
def spec_acs:
  ((capture("(?m)^(?<s>## 1\\.[\\s\\S]*?)(?=^## 2\\.|\\z)").s) // .)
  | [ match("(?m)^\\s*[-*]\\s+\\**(AC-?[0-9]+[a-z]?)\\b"; "g") | .captures[0].string ] | unique;

# $acs: ids from the spec; $cov: ac-coverage.json; $files: {path: content-contains-id map} computed by the caller as
# [{ac, file, exists, mentions}] -> list of problems (empty = every criterion has a real test or a justified manual check)
# $final = false (/mage:test, before review): a criterion that needs a slow test (browser, integration, api) may be
# "deferred": "<type>: <flow or case it will be tested in>"; that test is written and run in /mage:verify, after review.
# $final = true (/mage:verify, PR preflight): nothing may still be deferred.
def ac_deferred_rx: "^(browser|integration|api)\\s*:\\s*\\S.{4,}";
def ac_coverage_problems($acs; $cov; $checks; $final):
  ($cov.criteria // []) as $c
  | [ $acs[] as $id
      | ([$c[] | select(.ac == $id)] | first) as $e
      | if $e == null then "\($id): no entry in ac-coverage.json"
        elif (($e.tests // []) | length) == 0 then
          (if (($e.manual // "") | length) >= 10 then empty
           elif (($e.deferred // "") | tostring | test(ac_deferred_rx)) then
             (if $final then "\($id): its test is still deferred (\($e.deferred)); write and run it in /mage:verify" else empty end)
           elif ($e.deferred // null) != null then "\($id): deferred must read \"browser: <flow>\", \"integration: <case>\" or \"api: <case>\""
           else "\($id): no automated test and no manual-check justification" end)
        else ($e.tests[] | . as $t
              | ([$checks[] | select(.ac == $id and .file == $t.file)] | first) as $k
              | if $k == null or ($k.exists | not) then "\($id): test file \($t.file) does not exist"
                elif ($k.mentions | not) then "\($id): test file \($t.file) does not reference \($id) (name the test or add an @ac tag)"
                else empty end)
        end ];
def ac_coverage_problems($acs; $cov; $checks): ac_coverage_problems($acs; $cov; $checks; true);
# criteria whose test is deferred to /mage:verify -> ["AC3 (browser: guest checkout)"]
def ac_deferred($cov):
  [ ($cov.criteria // [])[] | select(((.tests // []) | length) == 0 and ((.manual // "") | length) < 10 and ((.deferred // "") | tostring | test(ac_deferred_rx)))
    | "\(.ac) (\(.deferred))" ];

# ============================================================================ bash guard

def bash_rules: [
  # ---- secrets
  ["deny", "\\b(cat|less|more|head|tail|bat|nl|strings|xxd|od|grep|rg|ag|awk|sed|cut|base64|cp|mv|ln|scp|rsync|tar|zip|curl|wget|jq|openssl|gpg|python3?|php|node|ruby|perl|vim?|nano|source|\\.)\\b[^|;&]*(app/etc/env\\.php|(^|[\\s/'\"])auth\\.json|(^|[\\s/'\"])\\.env(?!\\.(example|dist|sample|template))(\\.[\\w.-]+)?(\\s|$|['\"])|\\.magento\\.env\\.yaml\\.secret|id_(rsa|ed25519|ecdsa)|\\.(pem|key|p12|pfx)\\b|\\.npmrc\\b|\\.netrc\\b)",
   "Reading, copying or linking secret files (env.php, auth.json, .env, keys, tokens) is not permitted. Ask the developer for the specific non-secret value you need."],
  ["deny", "\\b(grep|egrep|fgrep|rg|ag|ack|find|tar|zip)\\b[^|;&]*(^|\\s)(\\./)?app/etc/?(\\s|$)",
   "Searching or archiving app/etc would expose env.php. Search app/code or another directory instead."],
  ["deny", "(^|[\\s;|&(])(printenv|env)\\s*($|\\|)|\\bset\\s*\\|\\s*grep|\\bexport\\s+-p\\b",
   "Dumping the environment can expose credentials. Ask for the specific variable instead."],
  ["deny", "bin/magento\\s+config:show\\b[^|;&]*(password|secret|token|key|api)",
   "Reading credential config values is not permitted."],
  # ---- remote code execution
  ["deny", "\\b(curl|wget)\\b[^|;]*\\|\\s*(sudo\\s+)?(ba|z|da)?sh\\b", "Piping downloaded scripts into a shell is not permitted."],
  # ---- production / deployment / infrastructure
  ["deny", "\\bmagento-cloud\\b.*(\\s-e\\s*|--environment[=\\s]+|\\s)(production|prod|master|main)\\b",
   "Operations against production Adobe Commerce Cloud environments are never performed by AI."],
  ["deny", "\\bmagento-cloud\\s+(environment:)?(deploy|redeploy|push|merge|activate|delete|deactivate|synchronize|sync|branch)\\b",
   "Cloud environment deployment/merge/sync must be done by a human through the release process."],
  ["deny", "\\b(terraform\\s+(apply|destroy)|pulumi\\s+(up|destroy)|helm\\s+(install|upgrade|uninstall|delete)|kubectl\\s+(apply|delete|scale|rollout|edit|patch|replace))\\b",
   "Infrastructure changes are not performed by AI. Prepare the change for human review instead."],
  ["deny", "\\b(cap|dep|deployer|envoy)\\s+(deploy|production)\\b|\\bbin/magento\\s+deploy:mode:set\\s+production\\b",
   "Deployments are never triggered automatically."],
  ["deny", "\\bssh\\b[^|;&]*\\b(prod|production|live)\\b", "Connecting to production hosts is not permitted."],
  # ---- git governance
  ["deny", "\\bgit\\s+push\\b[^|;&]*(\\s--force(-with-lease)?\\b|\\s-f\\b|\\s\\+\\S)", "Force-push is not permitted."],
  ["deny", "\\bgh\\s+pr\\s+merge\\b|\\bgh\\s+api\\b[^|;&]*/merge\\b|\\bglab\\s+mr\\s+merge\\b", "Pull requests are never merged automatically."],
  ["deny", "\\bgit\\s+(commit|push)\\b[^|;&]*--no-verify\\b", "Skipping git hooks (--no-verify) is not permitted."],
  # ---- workflow integrity
  ["deny", "(>|\\btee\\b|\\bcp\\b|\\bmv\\b|\\btouch\\b|\\bln\\b|\\binstall\\b|sed\\s+-i|\\bpython3?\\b|\\bphp\\b|\\bnode\\b|\\bperl\\b|\\bruby\\b|\\bdd\\b|\\bjq\\b|\\bprintf\\b|\\becho\\b)[^|;&]*(phase-grant|spec-lock)\\.json",
   "Phase grants and spec locks are written only by the workflow: a grant when the developer types a /mage: command, the lock when /mage:implement starts."],
  ["deny", "\\.ai-workflow/audit\\.jsonl[^|;&]*(>|\\brm\\b|truncate|sed\\s+-i)|(>|\\brm\\s+(-\\w+\\s+)*)\\S*\\.ai-workflow/audit\\.jsonl",
   "The audit log is append-only."],
  # ---- destructive filesystem
  ["deny", "\\brm\\s+(-\\w+\\s+)*-\\w*[rR]\\w*\\s+(-\\w+\\s+)*(/|~|\\$HOME|\\*|\\.|\\.\\.)(\\s|$)", "Recursive delete of root/home/whole project is not permitted."],
  ["ask", "\\brm\\s+(-\\w+\\s+)*-\\w*[rR]\\w*\\b", "Recursive delete - confirm the target is a disposable generated directory."],
  ["ask", "\\bgit\\s+(reset\\s+--hard|clean\\s+-\\w*[fd]|checkout\\s+--\\s+\\.|restore\\s+\\.|stash\\s+(drop|clear))", "This discards local work. Confirm."],
  ["ask", "\\bchmod\\s+(-R\\s+)?777\\b|\\bchown\\s+-R\\b|\\bsudo\\b", "Privileged or permission-changing command. Confirm."],
  # ---- database
  ["ask", "\\b(drop\\s+(database|schema|table|index|column)|truncate(\\s+table)?\\s+\\w)",
   "DESTRUCTIVE DATABASE OPERATION. Requires explicit human approval; verify this is a local/disposable database."],
  ["ask", "\\bdelete\\s+from\\b|\\bupdate\\s+\\w+\\s+set\\b|\\balter\\s+table\\b|\\binsert\\s+into\\b",
   "Direct data modification. Prefer a data patch. Confirm target database is local."],
  ["ask", "\\b(db:drop|db:import|db:query|db:create|setup:uninstall|setup:rollback|setup:install|setup:db-data:upgrade)\\b",
   "Database-level Magento/n98 command. Confirm target is local."],
  ["ask", "\\bdocker(-compose|\\s+compose)?\\b[^|;&]*\\b(down\\s+(-\\w+\\s+)*-v\\b|down\\s+--volumes|volume\\s+(rm|prune)|system\\s+prune)",
   "This deletes container volumes (likely the local database). Confirm."],
  ["ask", "\\b(mysql|mariadb|psql|redis-cli\\s+(flushall|flushdb))\\b", "Direct database/cache client access. Confirm."],
  # ---- dependency / environment changes
  ["ask", "\\bcomposer\\s+(require|remove|update|upgrade|config)\\b",
   "Composer dependency change affects composer.lock and deployment. Confirm it is in the approved plan."],
  ["ask", "\\bbin/magento\\s+(setup:config:set|config:set|config:sensitive:set|app:config:dump|app:config:import|admin:user:create|module:(enable|disable|uninstall)|setup:store-config:set|maintenance:enable|deploy:mode:set|indexer:set-mode)\\b",
   "Changes environment/store configuration. Confirm."],
  ["ask", "\\bgit\\s+push\\b", "Pushing makes changes visible to others. Confirm branch and remote."],
  ["ask", "\\bgh\\s+(pr\\s+(create|edit|close|review)|issue\\s+(create|edit|close|comment)|release)\\b", "Writes to GitHub. Confirm."],
  ["ask", "\\b(magento-cloud|ece-tools|aws|gcloud|az|doctl)\\b", "Cloud/infrastructure CLI. Confirm the command is read-only or approved."],
  ["ask", "\\b(curl|wget|http|httpie)\\b[^|;&]*\\s(-X\\s*(POST|PUT|PATCH|DELETE)|--data|-d\\s|--upload-file|-F\\s)",
   "Outbound request that sends data. Confirm no client data leaves approved systems."]
];

def regenerable_dirs: ["generated/","var/cache/","var/page_cache/","var/view_preprocessed/","var/di/","var/generation/",
  "pub/static/frontend/","pub/static/adminhtml/","pub/static/_cache/","pub/static/deployed_version.txt","node_modules/","var/tmp/"];

# plain `rm -rf <targets>` where every target is a Magento build directory -> no prompt
def only_regenerable_rm:
  if test("[;&|`$\"']") then false else
    (split(" ") | map(select(. != ""))) as $t
    | ($t | index("rm")) as $i
    | if $i == null then false else
        [ $t[$i + 1:][] | select(startswith("-") | not) | sub("^\\./"; "") ] as $targets
        | ($targets | length) > 0
          and ($targets | all(. as $x | ($x | contains("..") | not)
                 and (regenerable_dirs | any(. as $d | $x == ($d | rtrimstr("/")) or ($x | startswith($d))))))
      end
  end;

def protected_push($eff):
  (capture("\\bgit\\s+push\\b(?<a>[^|;&]*)")? // null) as $m
  | if $m == null then null else
      first( $m.a | split(" ")[] | select(. != "") | split(":") | last | ltrimstr("+") | ltrimstr("refs/heads/")
             | . as $target | select((gp($eff; "git.protected_branches") // []) | any(. as $g | $target | glob_match($g))) ) // null
    end;

# -> {decision, reason} | null
def check_bash($eff):
  . as $cmd
  | if ($cmd | test("^\\s*$")) then null
    elif ($cmd | test("\\brm\\b")) and ($cmd | only_regenerable_rm) then null
    else ($cmd | protected_push($eff)) as $pb
      | if $pb != null then {decision: "deny", reason: "Pushing to protected branch '\($pb)' is not permitted. Push a feature branch and open a PR."}
        else [ bash_rules[] | select(. as $r | $cmd | test($r[1]; "i")) ] as $hits
          | (first($hits[] | select(.[0] == "deny")) // first($hits[] | select(.[0] == "ask")) // null) as $h
          | if $h == null then null else {decision: $h[0], reason: $h[2]} end
        end
    end;

# Shell commands that write project files. Outside a phase that may change files, these are denied so that phase
# work cannot be done from a normal prompt by going around the Edit/Write guard. /tmp and /dev are always fine.
def bash_write_rx:
  "(^|[^0-9&>-])>>?\\s*(?!/dev/|/tmp/|&|\\$TMPDIR|\\$\\{TMPDIR)[^\\s|;&]+"
  + "|\\bsed\\s+(-[a-zA-Z]+\\s+)*-[a-zA-Z]*i|\\bperl\\s+-[a-zA-Z]*i|\\btee\\b(?!\\s+(-a\\s+)?/(dev|tmp)/)"
  + "|\\bgit\\s+(apply|am|cherry-pick|restore|revert)\\b|\\bgit\\s+checkout\\s+(\\S+\\s+)?--\\s|\\bpatch\\s+-p"
  + "|\\b(cp|mv|rm|touch|mkdir)\\s+[^|;&]*\\b(app/(code|design|i18n)|dev/tests|tests?/|e2e/)";

# ============================================================================ risk

def path_rx: "`([A-Za-z0-9_.\\-/]+\\.(?:php|phtml|xml|graphqls|json|js|ts|tsx|less|css|html|yaml|yml|csv|lock|md|neon|sh))`";

# spec/plan text -> paths listed under "Files likely to change" ([] if the section is missing)
def planned_files:
  ((capture("(?im)^#+[^\\n]*files likely to change[^\\n]*\\n(?<s>[\\s\\S]*?)(?=^#+\\s|\\z)") | .s) // "")
  | [ match(path_rx; "g") | .captures[0].string ] | unique;

# changed files that the plan did not list: deterministic input for the diff-reviewer and a PR warning
# (workflow configuration under .claude/ is not product code and is never "unplanned")
def unplanned_files($files; $spec_text):
  ($spec_text | planned_files) as $p | [ $files[] | select(startswith(".claude/") | not) | select(. as $f | $p | index([$f]) | not) ];

def classify_files($files; $eff):
  ($files | map(. as $f | gp($eff; "risk.high_risk_paths") as $g | ($f | first_glob($g)) as $hit | select($hit != null)
                | "\($f) matches high-risk rule \($hit)")) as $hits
  | (gp($eff; "risk.high_risk_file_threshold") // 15) as $th
  | ($files | length) as $n
  | if ($hits | length) > 0 or $n >= $th then
      {risk: "high", reasons: ($hits + (if $n >= $th then ["\($n) files >= threshold \($th)"] else [] end))}
    elif $n >= ([5, ($th / 2 | floor)] | max) then {risk: "medium", reasons: ["\($n) files changed"]}
    else {risk: "low", reasons: []} end;

def level_idx: {"low": 0, "medium": 1, "high": 2}[.];

def classify_plan($eff):
  . as $text
  | ((capture("(?im)^#+[^\\n]*files likely to change[^\\n]*\\n(?<s>[\\s\\S]*?)(?=^#+\\s|\\z)") | .s) // $text) as $section
  | [ $section | match(path_rx; "g") | .captures[0].string ] | unique as $files
  | classify_files($files; $eff) as $c
  | (($text | capture("(?im)^\\W*risk(?:\\s+level)?\\W*[:=]\\W*(?<l>low|medium|high)\\b") | .l | ascii_downcase) // null) as $declared
  | if $declared != null and ($declared | level_idx) > ($c.risk | level_idx) then
      {risk: $declared, reasons: (["declared \($declared) in plan"] + $c.reasons)}
    elif $declared == null then
      {risk: (if $c.risk == "low" then "medium" else $c.risk end), reasons: ($c.reasons + ["plan does not declare a risk level"])}
    else $c end
  | if .risk == "low" then
      [ (gp($eff; "risk.high_risk_keywords") // [])[] | . as $k | select($text | test("\\b" + $k + "\\b"; "i")) ] as $kw
      | if ($kw | length) >= 2 then .risk = "medium" | .reasons += ["sensitive topics mentioned: \($kw[0:4] | join(", "))"] else . end
    else . end
  | . + {files: $files};

# a high-risk file the plan does not list is a scope change: ask, so the developer updates the plan (which voids any
# approval and re-runs the risk check) instead of the AI silently widening an approved or low-risk change
def scope_check($rel; $eff; $state):
  if $state.plan == null or ($state.plan | planned_files | length) == 0 then null
  else ($rel | first_glob(gp($eff; "risk.high_risk_paths") // [])) as $hit
    | if $hit != null and ($state.plan | planned_files | index([$rel]) | not) then
        {decision: "ask", reason: "'\($rel)' is high-risk (rule '\($hit)') and is not in the spec's \"Files likely to change\". This widens the spec's scope: stop and ask the developer to add it to the plan with /mage:spec, then restart with /mage:implement."}
      else null end
  end;

# plan vs actual diff. -> {blockers, warnings}. Deleted files count as changed for risk.
def scope_vs_plan($files; $plan_text; $eff):
  ($plan_text | classify_plan($eff)) as $pr
  | classify_files($files; $eff) as $dr
  | ($plan_text | planned_files) as $planned
  | [ $files[] | select(startswith(".claude/") | not) | select(. as $f | $planned | index([$f]) | not)
      | select(first_glob(gp($eff; "risk.high_risk_paths") // []) != null) ] as $unp_high
  | {blockers: (
       (if ($dr.risk | level_idx) > ($pr.risk | level_idx) and $dr.risk == "high" then
          ["The change is HIGH risk but the spec plan was assessed as \($pr.risk | ascii_upcase) (\($dr.reasons[0:3] | join("; "))). Update the plan with /mage:spec to cover it, then restart from /mage:implement."]
        else [] end)
     + (if ($unp_high | length) > 0 then ["High-risk files changed outside the plan: \($unp_high | join(", ")). Add them to \"Files likely to change\" with /mage:spec, then restart from /mage:implement."] else [] end)),
     warnings: (if ($dr.risk | level_idx) > ($pr.risk | level_idx) and $dr.risk != "high" then
          ["The change is \($dr.risk) risk but the plan was assessed as \($pr.risk) (\($dr.reasons[0:2] | join("; ")))."] else [] end)};

# $state: {ticket, plan, plan_sha, spec_sha, lock, grant, session}
# The phase grant is written by the UserPromptExpansion hook when the developer TYPES /mage:<phase> <KEY>; Claude cannot
# create it. A grant from another Claude session does not count.
def active_grant($state):
  $state.grant as $g
  | if $g == null then null
    elif ($g.session_id // "") != "" and ($state.session // "") != "" and $g.session_id != $state.session then null
    else $g end;

# The spec lock is written when /mage:implement starts: running that command IS the developer's approval of the spec.
# -> {ok, message}
def spec_lock_status($state):
  if $state.ticket == null then {ok: false, locked: false, message: "no active ticket"}
  elif $state.lock == null then
    {ok: false, locked: false, message: "\($state.ticket): implementation has not been started. Review the spec, then run /mage:implement \($state.ticket)."}
  elif $state.lock.spec_sha256 != $state.spec_sha then
    {ok: false, locked: true, message: "\($state.ticket): the spec changed after /mage:implement started (\($state.lock.locked_at), by \($state.lock.locked_by // "?")). The flow is stopped. Review the spec change, then run /mage:implement \($state.ticket) to start again from implementation."}
  else {ok: true, locked: true, message: "\($state.ticket): spec approved by running /mage:implement (\($state.lock.locked_by // "?"), \($state.lock.locked_at)); unchanged since"} end;

def write_phases: ["implementation", "testing", "verify", "docs", "onboard"];

# $state.grant: the active phase grant (see hooks.sh phase-grant) -> {decision, reason} | null
def check_bash_phase($eff; $state):
  if gp($eff; "workflow.enforce_phase_commands") == false then null
  elif (test(bash_write_rx) | not) then null
  elif test("^\\s*(git\\s+commit|gh\\s+(pr|issue)\\s)[^;&|`]*$") then null   # a ">" inside a commit/PR message is text, not a redirect
  else (active_grant($state)) as $g
    | if $g != null and (write_phases | index([$g.phase])) then null
      else {decision: "deny", reason: ("This command writes project files, and "
             + (if $g == null then "no workflow phase is active" else "the active phase (/mage:\($g.phase | phase_cmd)) does not change files" end)
             + ". Code is changed only inside /mage:implement, tests inside /mage:implement, /mage:test or /mage:verify, which the developer types. A normal prompt cannot start a phase: tell the developer the command to run.")}
      end
  end;

# which kind of project file a path is, for the phase write policy
def write_area($rel; $eff):
  (gp($eff; "spec.dir") // "specs" | rtrimstr("/")) as $sd
  | if ($rel | startswith($sd + "/")) then "spec"
    elif ($rel | first_glob(gp($eff; "workflow.test_paths") // [])) != null then "test"
    elif ($rel | startswith("docs/")) or ($rel | test("(^|/)README\\.md$")) or ($rel | startswith((gp($eff; "docs.adr_dir") // "docs/adr") + "/")) then "docs"
    elif ($rel | first_glob(gp($eff; "workflow.setup_paths") // [])) != null then "setup"
    else "code" end;

def area_phases: {spec: ["spec", "implementation", "testing", "review", "verify", "pr", "docs"], test: ["implementation", "testing", "verify", "onboard"],
                  docs: ["implementation", "docs"], setup: ["onboard", "implementation"], code: ["implementation"]};

def phase_write_check($rel; $eff; $state):
  write_area($rel; $eff) as $area
  | area_phases[$area] as $ok
  | active_grant($state) as $g
  | if $g == null or ($ok | index([$g.phase]) | not) then
      {decision: "deny", reason: ("'\($rel)' (\($area)) may only be changed inside " + ([$ok[] | select(. != "onboard") | "/mage:\(phase_cmd)"] + (if $ok | index(["onboard"]) then ["/mage:onboard"] else [] end) | join(", "))
        + (if $g == null then ", and no workflow phase is active" else "; the active phase is /mage:\($g.phase | phase_cmd)" end)
        + ". Phases start only when the developer types the command; a normal prompt cannot start one. Tell the developer which command to run.")}
    elif $g.phase == "implementation" and ($area == "code" or $area == "test") then
      spec_lock_status($state) as $l
      | if ($l.ok | not) then {decision: "deny", reason: $l.message} else scope_check($rel; $eff; $state) end
    else null end;

# ============================================================================ file guard

def secret_exceptions: [".env.example", ".env.dist", ".env.sample", ".env.template", "env.php.sample", "auth.json.sample"];
def write_tools: ["Edit", "Write", "MultiEdit", "NotebookEdit"];

# $rel: project-relative path or null (outside project). -> {decision, reason} | null
def check_file($tool; $rel; $abs; $eff; $state):
  (gp($eff; "safety.secret_files") // []) as $sg
  | ($rel // "" | split("/") | last) as $base
  | ( if $rel != null and (secret_exceptions | index([$base]) | not) then
        (($rel | first_glob($sg)) // ($base | first_glob([$sg[] | select(contains("/") | not)]))) as $hit
        | if $hit != null then {decision: "deny", reason: "'\($rel)' matches secret-file rule '\($hit)'. Secrets must not be read or written by AI. Ask the developer for the non-secret detail you need."}
          else null end
      else null end ) as $secret
  | if $secret != null then $secret
    elif (write_tools | index([$tool])) == null then null
    elif $rel == null then {decision: "ask", reason: "Writing outside the project directory (\($abs)). Confirm."}
    elif ($rel | glob_match(".ai-workflow/*/spec-lock.json")) or $rel == ".ai-workflow/phase-grant.json" then
      {decision: "deny", reason: "Phase grants and spec locks are written only by the workflow (a typed /mage: command; /mage:implement starting)."}
    elif $rel == ".ai-workflow/audit.jsonl" then {decision: "deny", reason: "The audit log is append-only and written by hooks only."}
    else ($rel | first_glob(gp($eff; "safety.protected_paths"))) as $hit
      | if $hit != null then
          ({"vendor/**": "Never modify vendor code. Use a plugin, preference, observer or a composer patch declared in the plan.",
            "generated/**": "generated/ is build output; regenerate with setup:di:compile instead."}[$hit] // "This path is protected by company/project policy.") as $why
          | {decision: "deny", reason: ("'\($rel)' is protected (rule '\($hit)'). " + $why)}
        elif ($rel | startswith(".claude/mage/phases/")) then
          {decision: "ask", reason: "Changing a project phase add-on (\($rel)) changes the steps the team's workflow runs. Project lead should approve."}
        elif $rel == ".claude/magento-workflow.json" or ($rel | startswith(".claude/agents/")) or ($rel | startswith(".claude/skills/")) or $rel == "CLAUDE.md" then
          {decision: "ask", reason: "Changing workflow configuration/instructions (\($rel)). Project lead should approve."}
        elif ($rel | startswith(".ai-workflow/")) then null
        elif gp($eff; "workflow.enforce_phase_commands") != false then phase_write_check($rel; $eff; $state)
        else null end
    end;

# Grep: $rel / $rel_real = target relative to the project (may be "" when outside); $glob = Grep's glob filter
def grep_check($rel; $rel_real; $glob; $eff):
  (gp($eff; "safety.secret_files") // []) as $sg
  | [$rel, $rel_real] | map(select(. != "")) as $targets
  | if ($targets | any(. as $t | ($t | first_glob($sg)) != null)) then
      {decision: "deny", reason: "Grep on a secret file is not permitted."}
    elif ($targets | any(test("(^|/)app/etc/?$"))) then
      {decision: "deny", reason: "Searching app/etc would read env.php. Search app/code or another directory instead."}
    elif $glob != "" and ($glob | test("env\\.php|auth\\.json|(^|[^a-z0-9])\\.env|\\.(pem|key|p12|pfx)\\b|id_(rsa|ed25519|ecdsa)|npmrc|netrc")) then
      {decision: "deny", reason: "This Grep glob targets secret files."}
    else null end;

# ============================================================================ redaction, scanning

# Audit-log redaction for shell commands (the only free text the audit log keeps). Order matters: specific shapes
# first, then the high-entropy catch-all. Over-redaction is acceptable; a leak is not. Truncation happens AFTER redaction.
def redact_entropy:   # long random-looking tokens: >= 32 chars with upper, lower and >= 3 digits, or exactly 32 hex
  gsub("(?<t>[A-Za-z0-9+/=_-]{32,})"; .t as $t
    | if ($t | test("^[a-f0-9]{32}$")) or (($t | test("[A-Z]")) and ($t | test("[a-z]")) and ([$t | scan("[0-9]")] | length) >= 3)
      then "***" else $t end);
def redact:
  gsub("-----BEGIN [A-Z ]*PRIVATE KEY-----[\\s\\S]*?(-----END [A-Z ]*PRIVATE KEY-----|$)"; "[REDACTED PRIVATE KEY]")
  | gsub("(?i)(?<k>authorization\\s*[:=]\\s*)(bearer\\s+|basic\\s+|token\\s+)?[^\\s'\"]+"; "\(.k)***")
  | gsub("(?i)\\b(?<k>bearer|basic)\\s+[A-Za-z0-9._~+/=-]{6,}"; "\(.k) ***")
  | gsub("(?i)(?<k>\\b[a-z][a-z0-9+.-]*://)[^/\\s:@'\"]+:[^@\\s'\"]+@"; "\(.k)***:***@")
  | gsub("(?i)(?<k>[?&](access_token|refresh_token|id_token|token|api_key|apikey|key|sig|signature|password|secret|auth|code|session|sid)=)[^&\\s'\"]+"; "\(.k)***")
  | gsub("(?i)(?<k>--(password|pass|passwd|db-password|admin-password|amqp-password|token|access-token|secret|api-key|key|auth|user-password|consumer-secret)(=|\\s+))('[^']*'|\"[^\"]*\"|\\S+)"; "\(.k)***")
  | gsub("(?<k>\\b(mysql|mysqldump|mariadb|mariadb-dump|mysqladmin)\\b[^|;&\\n]*?\\s-p)('[^']*'|\"[^\"]*\"|[^\\s'\"]+)"; "\(.k)***")
  | gsub("(?i)(?<k>\\s(-u|--user)\\s+[^:\\s]+:)\\S+"; "\(.k)***")
  | gsub("(?i)(?<k>\\b[a-z0-9_]*(password|passwd|pwd|secret|token|api[_-]?key|access[_-]?key|secret[_-]?key|client[_-]?secret|crypt[_-]?key|private[_-]?key|session[_-]?token)['\"]?\\s*(=>|=|:)\\s*)('[^']*'|\"[^\"]*\"|\\S+)"; "\(.k)***")
  | gsub("(?i)(?<k>['\"](key|password|crypt)['\"]\\s*=>\\s*)('[^']*'|\"[^\"]*\")"; "\(.k)'***'")
  | gsub("(?i)(?<k>\\b(aws_secret_access_key|aws_session_token|aws_access_key_id)\\s+)\\S+"; "\(.k)***")
  | gsub("\\b(?<k>AKIA|ASIA)[0-9A-Z]{16}\\b"; "\(.k)***")
  | gsub("\\b(?<k>gh[pousr]_|github_pat_|glpat-|xox[abpr]-|sk_live_|rk_live_|sk_test_|npm_)[A-Za-z0-9_-]{8,}"; "\(.k)***")
  | gsub("\\beyJ[A-Za-z0-9_-]{8,}\\.[A-Za-z0-9_-]{8,}\\.[A-Za-z0-9_-]{8,}"; "***jwt***")
  | redact_entropy
  | if length > 500 then .[0:500] + "...(truncated)" else . end;

# ============================================================================ conditional gates, waivers, new violations
def gate_key: if . == "phpcs" then "phpcs_magento2" else . end;

# triggers matched by the changed + deleted files -> [{gate, level, why, files}] (one entry per gate; required wins)
def triggered_gates($files; $eff):
  [ (gp($eff; "quality_gates.triggers") // [])[] | . as $t
    | [ $files[] | select(first_glob($t.when // []) != null) ] as $m
    | select(($m | length) > 0)
    | {gate: ($t.gate | gate_key), level: ($t.level // "required"), why: ($t.why // "matching files changed"), files: $m[0:3]} ]
  | group_by(.gate) | map((map(select(.level == "required")) | first) // first);

# a valid (unexpired, complete) waiver for this gate, or null
def active_waiver($gate; $eff; $today):
  [ (gp($eff; "quality_gates.exceptions") // [])[]
    | select((.gate | gate_key) == ($gate | gate_key) and (.reason // "") != "" and (.approved_by // "") != ""
             and ((.expires // "") | test("^[0-9]{4}-[0-9]{2}-[0-9]{2}$")) and .expires >= $today) ] | first // null;

# phpcs/phpstan JSON reports -> violations split into new (on lines this change added) and pre-existing.
# Report paths may be absolute or container paths, so a report path matches a changed file by suffix.
def split_violations($report; $added; $files):
  [ ($report.files // {}) | to_entries[] | .key as $path
    | ([ $files[] | . as $f | select($path == $f or ($path | endswith("/" + $f))) ] | first) as $f
    | select($f != null)
    | ([ ($added[$f] // [])[] | .[0] ]) as $lines
    | .value.messages[]?
    | {file: $f, line: (.line // 0), type: ((.type // "ERROR") | ascii_upcase), message: (.message // ""), source: (.source // .identifier // "")}
    | .line as $l | . + {new: (($lines | index([$l])) != null)} ]
  | {new: map(select(.new)), existing: map(select(.new | not))};

def secret_patterns: [
  ["private key", "-----BEGIN (RSA |EC |OPENSSH |DSA )?PRIVATE KEY-----"],
  ["AWS access key", "\\bAKIA[0-9A-Z]{16}\\b"],
  ["GitHub token", "\\bgh[pousr]_[A-Za-z0-9]{36,}\\b"],
  ["Slack token", "\\bxox[abpr]-[A-Za-z0-9-]{10,}"],
  ["Stripe live key", "\\b(sk|rk)_live_[A-Za-z0-9]{16,}"],
  ["Generic bearer token", "(?i)bearer\\s+[a-z0-9._\\-]{30,}"],
  ["Hardcoded credential", "(?i)['\"]?(password|passwd|secret|api_?key|access_?token|client_?secret)['\"]?\\s*(=>|=|:)\\s*['\"][^'\"\\s]{8,}['\"]"],
  ["Magento crypt key", "(?i)['\"]crypt['\"]\\s*=>\\s*\\[\\s*['\"]key['\"]\\s*=>\\s*['\"][a-f0-9]{32}"]
];

# $added: {file: [[line, text], ...]}, $files: [changed files]
def scan_secrets($added; $files; $eff):
  [ $files[] | . as $f | select(($f | first_glob(gp($eff; "safety.secret_files"))) != null
      and (secret_exceptions | index([$f | split("/") | last]) | not)) | "\(.): secret file is part of the change" ]
  + [ $added | to_entries[] | .key as $f | .value[] | . as [$n, $t]
      | secret_patterns[] | . as [$name, $rx]
      | select(($t | test($rx)) and ($t | test("example|placeholder"; "i") | not))
      | "\($f):\($n): \($name)" ];

def forbidden_rules: [
  ["error", "ObjectManager::getInstance\\(\\)", "Direct ObjectManager usage; inject dependencies via constructor.", "\\.php$"],
  ["error", "\\b(var_dump|print_r|var_export|dd|dump)\\s*\\(", "Debug output left in code.", "\\.(php|phtml)$"],
  ["error", "(?<![\\w>:$])(die|exit)\\s*\\(?", "die/exit in application code.", "\\.php$"],
  ["error", "\\beval\\s*\\(", "eval() is forbidden.", "\\.(php|phtml)$"],
  ["error", "\\$_(GET|POST|REQUEST|COOKIE|SERVER)\\b", "Superglobal access; use RequestInterface.", "\\.(php|phtml)$"],
  ["error", "(?<!->)\\bunserialize\\s*\\(", "Native unserialize(); use Magento\\Framework\\Serialize\\SerializerInterface.", "\\.php$"],
  ["error", "->query\\(\\s*['\"][^'\"]*['\"]\\s*\\.\\s*\\$|\"(SELECT|UPDATE|DELETE|INSERT)[^\"]*\\$\\w+", "Possible SQL built by string concatenation; use bound parameters / Select.", "\\.php$"],
  ["warning", "\\bmd5\\s*\\(|\\bsha1\\s*\\(", "Weak hash; never for passwords/tokens (use EncryptorInterface).", "\\.php$"],
  ["warning", "\\bcurl_init\\s*\\(", "Raw cURL; prefer Magento\\Framework\\HTTP\\ClientInterface.", "\\.php$"],
  ["warning", "<\\?=\\s*\\$(block|this|viewModel|escaper)?->(?!escape|getChildHtml|getChildChildHtml|getBlockHtml|toHtml|getLayout|fetchView|renderChild)\\w+\\(", "Unescaped output in template; use $escaper->escapeHtml/escapeHtmlAttr/escapeUrl/escapeJs.", "\\.phtml$"],
  ["warning", "(?i)->(info|debug|error|warning|critical)\\([^)]*(password|token|card|cvv|secret)", "Possible sensitive data in log statement.", "\\.php$"],
  ["warning", "->(load|save|delete)\\(\\s*\\$\\w+\\s*\\)\\s*;", "Deprecated model load/save; use repositories/resource models.", "\\.php$"],
  ["warning", "\\bcatch\\s*\\(\\s*\\\\?(Exception|Throwable)\\s+\\$\\w+\\s*\\)\\s*\\{\\s*\\}", "Empty catch swallows errors.", "\\.php$"]
];

# -> {errors: [...], warnings: [...]}
def scan_forbidden($added; $eff):
  (["app/"] + [ (gp($eff; "code.custom_module_paths") // [])[] | rtrimstr("/") + "/" ]) as $roots
  | [ $added | to_entries[] | .key as $f
      | if ($f | startswith("vendor/")) then {level: "error", text: "\($f): change inside vendor/"}
        elif ($roots | any(. as $r | $f | startswith($r))) | not then empty
        else ($f | test("/Test/")) as $is_test
          | .value[] | . as [$n, $t]
          | forbidden_rules[] | . as [$lvl, $rx, $msg, $ff]
          | select(($f | test($ff)) and ($t | test($rx)))
          | select(($is_test and ($lvl == "warning" or ($msg | test("ObjectManager")))) | not)
          | {level: $lvl, text: "\($f):\($n): \($msg)  | \($t | ltrimstr(" ") | .[0:120])"}
        end ]
  | {errors: [ .[] | select(.level == "error") | .text ], warnings: [ .[] | select(.level == "warning") | .text ]};

# ============================================================================ review findings

def review_findings:
  [ match("```json\\s+review-findings\\s*\\n([\\s\\S]*?)```"; "g") | .captures[0].string ]
  | if length == 0 then null
    else map(try fromjson catch error("invalid findings JSON")) | map(if type == "array" then .[] else (.findings // [])[] end) end;
