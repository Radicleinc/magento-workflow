#!/usr/bin/env bash
# discover-project.sh - deterministic Magento project discovery for onboarding (no AI).
#
# Reads repository metadata only. Never reads app/etc/env.php or auth.json; from .env it reads only an
# allow-list of non-secret dev-environment keys.
#
#   discover-project.sh [--project DIR]                  facts (JSON)
#   discover-project.sh --draft-config [--project DIR]   draft .claude/magento-workflow.json
#   discover-project.sh --apply --yes [--project DIR]    write missing onboarding files (never overwrites)

# shellcheck source=lib/common.sh
. "$(dirname "$0")/lib/common.sh"
mage_require_deps

MODE=facts; YES=0; PROJECT=""
while [ $# -gt 0 ]; do
  case "$1" in --draft-config) MODE=draft; shift ;; --apply) MODE=apply; shift ;; --yes) YES=1; shift ;; --project) PROJECT="$2"; shift 2 ;; *) shift ;; esac
done
P="$(mage_project_dir "$PROJECT")"; [ -n "$PROJECT" ] && P="$(cd "$PROJECT" && pwd)"
cd "$P" || exit 1

jfile() { if [ -f "$1" ] && jq -e . "$1" >/dev/null 2>&1; then cat "$1"; else echo '{}'; fi; }
first_existing() { local c; for c in "$@"; do [ -e "$c" ] && { echo "$c"; return; }; done; }
yaml_val() { [ -f "$1" ] && sed -n "s/^[[:space:]]*$2[[:space:]]*:[[:space:]]*['\"]\{0,1\}\([^'\"#]*\).*/\1/p" "$1" | head -1 | sed 's/[[:space:]]*$//'; }

# ------------------------------------------------------------------ composer
# Both files go to jq on stdin: composer.lock is often several MB, far beyond the command-line argument limit
# (128 KB per argument on Linux, 1 MB in total on macOS).
COMPOSER="$(jfile composer.json)"
COMP="$({ printf '%s\n' "$COMPOSER"; jfile composer.lock; } | jq -s -c '
  .[0] as $c | .[1] as $l
  | (($c.require // {}) + ($c["require-dev"] // {})) as $req
  | ((($l.packages // []) + ($l["packages-dev"] // [])) | map({key: .name, value: .}) | from_entries) as $pk
  | def ver($n): ($pk[$n].version // $req[$n] // null) | if . == null then null else ltrimstr("v") end;
    def has($n): ($req[$n] != null) or ($pk[$n] != null);
  ([ ["magento/magento-cloud-metapackage","adobe-commerce-cloud"], ["magento/product-enterprise-edition","adobe-commerce"],
     ["magento/product-community-edition","magento-open-source"], ["mage-os/product-community-edition","mage-os"] ]
   | map(select(has(.[0])))) as $eds
  | ($eds | first | .[1] // null) as $edition
  | ([$eds[] | select(.[0] != "magento/magento-cloud-metapackage") | ver(.[0])] | first // (if has("magento/framework") then ver("magento/framework") else null end)
     // ([$eds[] | ver(.[0])] | first)) as $mver
  | ([ $pk[] | select((.type // "") | IN("magento2-module","magento2-theme","magento2-component","magento2-language"))
       | .name | select((startswith("magento/") or startswith("mage-os/")) | not) ] | unique) as $tp0
  | (if ($pk | length) == 0 then [$req | keys[] | select(contains("/") and ((startswith("magento/") or startswith("mage-os/") or startswith("ext-")) | not))] else $tp0 end) as $tp
  | { name: $c.name, edition: $edition, magento_version: $mver,
      php_constraint: ($c.config.platform.php // $req.php // null),
      third_party_modules: $tp, third_party_count: ($tp | length),
      hyva_packages: ([($pk | keys[]), ($req | keys[])] | map(select(startswith("hyva-themes/"))) | unique),
      tools: { magento_coding_standard: has("magento/magento-coding-standard"), phpstan: has("phpstan/phpstan"),
               phpstan_magento: has("bitexpert/phpstan-magento"), psalm: has("vimeo/psalm"), rector: has("rector/rector"),
               php_cs_fixer: has("friendsofphp/php-cs-fixer"), phpunit: has("phpunit/phpunit"), grumphp: has("phpro/grumphp"),
               mftf: has("magento/magento2-functional-testing-framework"),
               composer_patches: (has("cweagans/composer-patches") or has("vaimo/composer-patches")),
               n98_magerun2: (has("n98/magerun2-dist") or has("n98/magerun2")) },
      has_lock: (($pk | length) > 0),
      patches: (($c.extra.patches // {}) | keys | .[0:50]) }')"

# ------------------------------------------------------------------ runtime (env allow-list only)
ENV_ALLOW='^(WARDEN_ENV_TYPE|WARDEN_ENV_NAME|PHP_VERSION|MYSQL_DISTRIBUTION|MYSQL_DISTRIBUTION_VERSION|MARIADB_VERSION|WARDEN_OPENSEARCH|OPENSEARCH_VERSION|WARDEN_ELASTICSEARCH|ELASTICSEARCH_VERSION|WARDEN_REDIS|REDIS_VERSION|WARDEN_VALKEY|VALKEY_VERSION|WARDEN_RABBITMQ|RABBITMQ_VERSION|WARDEN_VARNISH|VARNISH_VERSION|COMPOSER_VERSION|NODE_VERSION)='
ENVJ="$( { [ -f .env ] && grep -E "$ENV_ALLOW" .env; } | sed 's/["'"'"']//g' | jq -R 'split("=") | {key: .[0], value: (.[1:] | join("="))}' | jq -s -c 'from_entries')"
[ -z "$ENVJ" ] && ENVJ='{}'
envv() { jq -r --arg k "$1" '.[$k] // empty' <<<"$ENVJ"; }

TOOL=native; PREFIX=""; PHPV=""
if [ -d .warden ] || [ -n "$(envv WARDEN_ENV_TYPE)" ]; then TOOL=warden; PREFIX="warden env exec -T php-fpm"; PHPV="$(envv PHP_VERSION)"
elif [ -f .ddev/config.yaml ]; then TOOL=ddev; PREFIX="ddev exec"; PHPV="$(yaml_val .ddev/config.yaml php_version)"
elif [ -e bin/clinotty ]; then TOOL="docker-magento (markshust)"; PREFIX="bin/clinotty"
else
  DC="$(first_existing docker-compose.yml docker-compose.yaml compose.yaml compose.yml)"
  if [ -n "$DC" ]; then
    SVC="$(grep -E '^  (php-fpm|phpfpm|php|fpm|app)[[:space:]]*:' "$DC" | head -1 | sed 's/^  //; s/[[:space:]]*:.*//')"
    TOOL=docker-compose; PREFIX="docker compose exec -T ${SVC:-php-fpm}"
    PHPV="$(grep -oE 'php:[0-9]\.[0-9]+' "$DC" | head -1 | cut -d: -f2)"
  fi
fi
CLOUD_PHP=""
[ -f .magento.app.yaml ] && CLOUD_PHP="$(grep -E "^type:[[:space:]]*['\"]?php:" .magento.app.yaml | grep -oE '[0-9]\.[0-9]+' | head -1)"
[ -z "$PHPV" ] && PHPV="$CLOUD_PHP"

SERVICES='{}'
if [ -f .magento/services.yaml ]; then
  while IFS= read -r line; do
    n="$(echo "$line" | sed -E 's/.*type:[[:space:]]*["'"'"']?([a-z-]+):([0-9.]+).*/\1/')"; v="$(echo "$line" | sed -E 's/.*type:[[:space:]]*["'"'"']?([a-z-]+):([0-9.]+).*/\2/')"
    SERVICES="$(jq -c --arg n "$n" --arg v "$v" '.[$n] //= $v' <<<"$SERVICES")"
  done < <(grep -E '^[[:space:]]+type:[[:space:]]*["'"'"']?[a-z-]+:[0-9.]+' .magento/services.yaml)
fi
DCTEXT="$(cat docker-compose.yml docker-compose.yaml compose.yaml 2>/dev/null)"
for svc in opensearch elasticsearch redis valkey rabbitmq mariadb mysql varnish; do
  v="$(printf '%s' "$DCTEXT" | grep -oiE "(^|[^a-z])${svc}[:/]?[0-9.]*" | head -1 | grep -oE '[0-9][0-9.]*' | head -1)"
  if printf '%s' "$DCTEXT" | grep -qiE "(^|[^a-z])$svc"; then SERVICES="$(jq -c --arg n "$svc" --arg v "${v:-present}" '.[$n] //= $v' <<<"$SERVICES")"; fi
done
for pair in WARDEN_OPENSEARCH:opensearch WARDEN_ELASTICSEARCH:elasticsearch WARDEN_REDIS:redis WARDEN_VALKEY:valkey WARDEN_RABBITMQ:rabbitmq WARDEN_VARNISH:varnish; do
  k="${pair%%:*}"; n="${pair##*:}"
  if [ "$(envv "$k")" = 1 ]; then
    vk="$(echo "$n" | tr '[:lower:]' '[:upper:]')_VERSION"
    SERVICES="$(jq -c --arg n "$n" --arg v "$(envv "$vk")" '.[$n] //= (if $v == "" then "present" else $v end)' <<<"$SERVICES")"
  fi
done
if [ -n "$(envv MYSQL_DISTRIBUTION)" ]; then
  SERVICES="$(jq -c --arg n "$(envv MYSQL_DISTRIBUTION)" --arg v "$(envv MYSQL_DISTRIBUTION_VERSION)" 'if (.mysql // .mariadb) == null then .[$n] = (if $v == "" then "present" else $v end) else . end' <<<"$SERVICES")"
fi
RUNTIME="$(jq -n -c --arg t "$TOOL" --arg p "$PREFIX" --arg v "$PHPV" --arg c "$CLOUD_PHP" --argjson s "$SERVICES" \
  '{tool: $t, exec_prefix: $p, php_version: (if $v == "" then null else $v end), services: $s} + (if $c != "" then {cloud_php: $c} else {} end)')"

# ------------------------------------------------------------------ modules, themes
MODULES='[]'; VENDORS='[]'
for reg in app/code/*/*/registration.php; do
  [ -f "$reg" ] || continue
  d="$(dirname "$reg")"; mod="$(basename "$d")"; ven="$(basename "$(dirname "$d")")"
  MODULES="$(jq -c --arg n "${ven}_$mod" --arg p "$d" \
    --argjson u "$([ -d "$d/Test/Unit" ] && echo true || echo false)" --argjson i "$([ -d "$d/Test/Integration" ] && echo true || echo false)" \
    --argjson s "$([ -f "$d/etc/db_schema.xml" ] && echo true || echo false)" --argjson w "$([ -f "$d/etc/webapi.xml" ] && echo true || echo false)" \
    --argjson g "$([ -f "$d/etc/schema.graphqls" ] && echo true || echo false)" \
    '. + [{name: $n, path: $p, has_unit_tests: $u, has_integration_tests: $i, has_db_schema: $s, has_webapi: $w, has_graphql: $g}]' <<<"$MODULES")"
  VENDORS="$(jq -c --arg v "$ven" '. + [$v] | unique' <<<"$VENDORS")"
done
THEMES='[]'
for tx in app/design/*/*/*/theme.xml; do
  [ -f "$tx" ] || continue
  td="$(dirname "$tx")"; name="$(basename "$td")"; ven="$(basename "$(dirname "$td")")"; area="$(basename "$(dirname "$(dirname "$td")")")"
  parent="$(sed -n 's:.*<parent>\([^<]*\)</parent>.*:\1:p' "$tx" | head -1)"
  THEMES="$(jq -c --arg a "$area" --arg n "$ven/$name" --arg p "$parent" '. + [{area: $a, name: $n, parent: (if $p == "" then null else $p end)}]' <<<"$THEMES")"
done
PATHREPOS="$(jq -c '[(.repositories // []) | if type == "array" then .[] else empty end | select(type == "object" and .type == "path") | .url]' <<<"$COMPOSER")"

# ------------------------------------------------------------------ frontend
PKG="$(jfile package.json)"
FRONTEND="$(jq -n -c --argjson c "$COMP" --argjson t "$THEMES" --argjson pkg "$PKG" --argjson pwa "$([ -d pwa-studio ] && echo true || echo false)" \
  --argjson tw "$(ls app/design/frontend/*/*/web/tailwind/tailwind.config.js >/dev/null 2>&1 && echo true || echo false)" '
  (($pkg.dependencies // {}) + ($pkg.devDependencies // {})) as $d
  | { hyva: ((($c.hyva_packages | length) > 0) or ($t | any((.parent // "") | startswith("Hyva/")))),
      "pwa-studio": ($pwa or ($d | keys | any(startswith("@magento/pwa") or startswith("@magento/venia")))),
      headless: ($d | has("next") or has("nuxt") or has("@vue-storefront/core")),
      luma: ($t | any((.parent // "") | IN("Magento/luma", "Magento/blank"))) } as $k
  | [$k | to_entries[] | select(.value) | .key] as $kinds
  | {frontend: (if ($kinds | length) == 1 then $kinds[0] elif ($kinds | length) > 1 then "mixed" else "luma" end),
     detected: (if ($kinds | length) > 0 then $kinds else ["luma (default, no custom theme found)"] end), tailwind: $tw}')"

# ------------------------------------------------------------------ conventions (sample <= 400 PHP files of custom modules)
PHPFILES="$(jq -r '.[].path' <<<"$MODULES" | while IFS= read -r d; do find "$d" -name '*.php' -type f 2>/dev/null; done | head -400)"
N=0; STRICT=0; PROMO=0; RO=0
if [ -n "$PHPFILES" ]; then
  N="$(printf '%s\n' "$PHPFILES" | grep -c .)"
  STRICT="$(printf '%s\n' "$PHPFILES" | while IFS= read -r f; do grep -l 'declare(strict_types=1)' "$f" 2>/dev/null; done | grep -c . || true)"
  PROMO="$(printf '%s\n' "$PHPFILES" | while IFS= read -r f; do tr '\n' ' ' <"$f" | grep -lE 'function __construct\([^)]*(private|protected|public)[[:space:]]+(readonly[[:space:]]+)?[?A-Za-z_\\]+[[:space:]]+\$' >/dev/null && echo x; done | grep -c . || true)"
  RO="$(printf '%s\n' "$PHPFILES" | while IFS= read -r f; do grep -lE '(^|[^[:alnum:]_])readonly([^[:alnum:]_]|$)' "$f" 2>/dev/null; done | grep -c . || true)"
fi
PCT() { if [ "$N" -gt 0 ]; then echo $(( ($1 * 100 + N / 2) / N )); else echo null; fi; }
CONV="$(jq -n -c --argjson n "$N" --argjson s "$(PCT "$STRICT")" --argjson p "$(PCT "$PROMO")" --argjson r "$(PCT "$RO")" \
  --arg rs "$(first_existing phpcs.xml phpcs.xml.dist .phpcs.xml dev/tests/static/phpcs.xml)" --argjson ec "$([ -f .editorconfig ] && echo true || echo false)" \
  '{sampled_php_files: $n, strict_types_pct: $s, ctor_promotion_pct: $p, readonly_pct: $r, phpcs_ruleset: (if $rs == "" then null else $rs end), editorconfig: $ec}')"

# ------------------------------------------------------------------ testing capabilities
UNIT_CFG="$(first_existing phpunit.xml phpunit.xml.dist dev/tests/unit/phpunit.xml dev/tests/unit/phpunit.xml.dist)"
INT_CFG="$(first_existing dev/tests/integration/phpunit.xml dev/tests/integration/phpunit.xml.dist)"
API_CFG="$(first_existing dev/tests/api-functional/phpunit_rest.xml dev/tests/api-functional/phpunit_rest.xml.dist dev/tests/api-functional/phpunit_graphql.xml dev/tests/api-functional/phpunit_graphql.xml.dist)"
STAN_CFG="$(first_existing phpstan.neon phpstan.neon.dist phpstan.dist.neon)"
PW_CFG="$(first_existing playwright.config.ts playwright.config.js)"
CY_CFG="$(first_existing cypress.config.js cypress.config.ts)"
TESTING="$(jq -n -c --argjson c "$COMP" --arg unit "$UNIT_CFG" --arg int "$INT_CFG" --argjson intdb "$([ -f dev/tests/integration/etc/install-config-mysql.php ] && echo true || echo false)" \
  --arg api "$API_CFG" --arg stan "$STAN_CFG" --arg pw "$PW_CFG" --arg cy "$CY_CFG" --argjson mftf "$([ -d dev/tests/acceptance ] && echo true || echo false)" \
  --argjson grum "$([ -f grumphp.yml ] || [ -f grumphp.yml.dist ] && echo true || echo false)" --arg npmtest "$(jq -r '.scripts.test // empty' <<<"$PKG")" '
  def n: if . == "" then null else . end;
  $c.tools as $t
  | {found: {unit_config: ($unit | n), integration_config: ($int | n), integration_db_config: $intdb, api_functional_config: ($api | n),
             phpstan_config: ($stan | n), mftf: ($mftf and $t.mftf), playwright: ($pw != ""), cypress: ($cy != ""), grumphp: $grum, npm_test_script: ($npmtest | n)},
     commands: ({
        phpcs: (if $t.magento_coding_standard then "vendor/bin/phpcs --standard=Magento2 --extensions=php,phtml" else null end),
        phpstan: (if $t.phpstan and $stan != "" then "vendor/bin/phpstan analyse -c \($stan) --no-progress" elif $t.phpstan then "vendor/bin/phpstan analyse --level=5 --no-progress" else null end),
        unit: (if $t.phpunit or $unit != "" then "vendor/bin/phpunit -c \(if $unit == "" then "dev/tests/unit/phpunit.xml.dist" else $unit end)" else null end),
        integration: (if $int != "" and $intdb then "cd dev/tests/integration && ../../../vendor/bin/phpunit {tests}" else null end),
        api_rest: (if ($api | test("rest")) then "vendor/bin/phpunit -c dev/tests/api-functional/phpunit_rest.xml {tests}" else null end),
        api_graphql: (if ($api | test("graphql")) then "vendor/bin/phpunit -c dev/tests/api-functional/phpunit_graphql.xml {tests}" else null end),
        di_compile: "bin/magento setup:di:compile",
        frontend: (if $pw != "" then "npx playwright test {tests}" elif $npmtest != "" then "npm test" elif $cy != "" then "npx cypress run" else null end)
      } | with_entries(select(.value != null))),
     notes: ((if $int != "" and ($intdb | not) then ["Integration tests configured but etc/install-config-mysql.php missing - needs a test DB before they can run."] else [] end)
             + (if $t.magento_coding_standard | not then ["magento/magento-coding-standard not installed - recommend composer require --dev magento/magento-coding-standard."] else [] end)
             + (if $pw == "" and $cy == "" then ["No browser test framework (Playwright/Cypress) found - frontend changes are verified manually unless one is added."] else [] end))}')"

# ------------------------------------------------------------------ CI / git
CI_FILES="$(for p in .github/workflows/*.yml .github/workflows/*.yaml .gitlab-ci.yml bitbucket-pipelines.yml Jenkinsfile azure-pipelines.yml .circleci/config.yml deploy.php Capfile .magento.app.yaml .magento.env.yaml; do [ -f "$p" ] && echo "$p"; done | jq -R . | jq -s -c .)"
CI="$(jq -c '{provider: (if any(startswith(".github/")) then "github-actions" elif index([".gitlab-ci.yml"]) then "gitlab-ci" elif index(["bitbucket-pipelines.yml"]) then "bitbucket"
              elif index(["Jenkinsfile"]) then "jenkins" elif index(["azure-pipelines.yml"]) then "azure-devops" else null end),
              deployment: (if index([".magento.app.yaml"]) then "adobe-commerce-cloud" elif index(["deploy.php"]) then "deployer" elif index(["Capfile"]) then "capistrano" else null end),
              files: .}' <<<"$CI_FILES")"
REMOTE="$(git remote get-url origin 2>/dev/null || true)"
LOG="$(git log -200 --pretty=%s 2>/dev/null || true)"
BRANCHES="$(git branch -a --format='%(refname:short)' 2>/dev/null || true)"
GIT="$(jq -n -c --arg remote "$REMOTE" --arg log "$LOG" --arg br "$BRANCHES" '
  ($log | [scan("\\b([A-Z][A-Z0-9]{1,9})-\\d+\\b")[0]]) as $keys
  | ($log | split("\n") | map(select(length > 0))) as $lines
  | {remote_host: (if $remote == "" then null else ($remote | sub("^.*@"; "") | sub("^https?://"; "") | split("/")[0] | split(":")[0]) end),
     jira_key: (if ($keys | length) == 0 then null else ($keys | group_by(.) | max_by(length) | .[0]) end),
     default_branch: (if ($br | test("(^|/)main$"; "m")) then "main" elif ($br | test("(^|/)master$"; "m")) then "master" else null end),
     conventional_commit_ratio: (if ($lines | length) == 0 then null else (([$lines[] | select(test("^(feat|fix|chore|docs|refactor|perf|test|ci|build)(\\(.+\\))?!?:"))] | length) / ($lines | length) * 100 | round / 100) end),
     uses_develop: ($br | test("(^|/)develop$"; "m"))}')"

IS_MAGENTO="$(jq -n --argjson c "$COMP" --argjson bm "$([ -e bin/magento ] && echo true || echo false)" '$c.edition != null or $bm')"
EXISTING="$(jq -n -c --arg cm "$(first_existing CLAUDE.md .claude/CLAUDE.md)" --argjson wc "$([ -f .claude/magento-workflow.json ] && echo true || echo false)" \
  --argjson cs "$([ -f .claude/settings.json ] && echo true || echo false)" \
  --argjson pa "$(for a in .claude/agents/*.md; do [ -f "$a" ] && basename "$a"; done | jq -R . | jq -s -c .)" \
  '{claude_md: (if $cm == "" then null else $cm end), workflow_config: $wc, claude_settings: $cs, project_agents: $pa}')"

FACTS="$(jq -n --arg d "$P" --argjson im "$IS_MAGENTO" --argjson comp "$COMP" --argjson rt "$RUNTIME" \
  --argjson mods "$(jq -n -c --argjson m "$MODULES" --argjson v "$VENDORS" --argjson pr "$PATHREPOS" --argjson t "$THEMES" '{custom_modules: $m, vendor_namespaces: $v, path_repositories: $pr, themes: $t}')" \
  --argjson fe "$FRONTEND" --argjson conv "$CONV" --argjson te "$TESTING" --argjson ci "$CI" --argjson git "$GIT" --argjson ex "$EXISTING" \
  '{project_dir: $d, is_magento: $im, composer: $comp, runtime: $rt, modules: $mods, frontend: $fe, conventions: $conv, testing: $te, ci: $ci, git: $git, existing: $ex}')"

draft() {
  jq '. as $f | $f.runtime.services as $s
    | def svc($names): ([$s | to_entries[] | select(.key | IN($names[])) | "\(.key) \(.value)"] | first) // null;
    { "$schema": "https://example.com/schemas/magento-workflow.schema.json", workflow_version: "^1.0",
      project: {name: ($f.composer.name // ($f.project_dir | split("/") | last)), client: "TODO", description: "TODO: one-line description of the store/business"},
      platform: {edition: ($f.composer.edition // "magento-open-source"), magento_version: ($f.composer.magento_version // "TODO"),
                 php_version: ($f.runtime.php_version // ($f.composer.php_constraint // "" | [scan("[0-9]+\\.[0-9]+")] | last) // "TODO"),
                 frontend: $f.frontend.frontend, search: (svc(["opensearch","elasticsearch"]) // "TODO"), cache: (svc(["redis","valkey"]) // "TODO"),
                 queue: (svc(["rabbitmq"]) // "mysql (db queue) or TODO"), database: (svc(["mysql","mariadb"]) // "TODO"),
                 full_page_cache: (if $s.varnish then "varnish" elif $f.composer.edition == "adobe-commerce-cloud" then "fastly" else "TODO" end)},
      runtime: ({tool: $f.runtime.tool, exec_prefix: $f.runtime.exec_prefix, magento_cli: "bin/magento"}
                + ({"warden": "warden env up", "ddev": "ddev start", "docker-compose": "docker compose up -d", "lando": "lando start"}[$f.runtime.tool // ""] as $sc
                   | if $sc != null then {start_command: $sc} else {} end)),
      code: {vendor_namespaces: $f.modules.vendor_namespaces,
             custom_module_paths: ([$f.modules.custom_modules[].path | split("/")[0:3] | join("/")] | unique | if length == 0 then ["app/code"] else . end),
             themes: [$f.modules.themes[] | select(.area == "frontend") | .name], coding_standard: "Magento2",
             strict_types: (($f.conventions.strict_types_pct // 0) >= 50), conventions_doc: null},
      modules: {third_party: $f.composer.third_party_modules[0:60], notes: "TODO: extensions with known quirks or that must not be modified"},
      integrations: [],
      apis: {rest: ($f.modules.custom_modules | any(.has_webapi)), graphql: ($f.modules.custom_modules | any(.has_graphql)), specs: []},
      testing: {commands: $f.testing.commands, coverage_command: null, notes: $f.testing.notes},
      ci: {provider: $f.ci.provider, files: $f.ci.files},
      deployment: {target: ($f.ci.deployment // "TODO"), notes: "TODO: how releases reach staging/production; who approves"},
      ticketing: {system: (if $f.git.jira_key then "jira" elif (($f.git.remote_host // "") | test("github")) then "github" elif (($f.git.remote_host // "") | test("gitlab")) then "gitlab" else "manual" end),
                  key_pattern: (if $f.git.jira_key then "\($f.git.jira_key)-\\d+" else null end), url: null},
      business_rules: [], compliance: [],
      extensions: {review_rules: [], agents: [], skills: []} }
    + (([$f.git.default_branch, (if $f.git.uses_develop then "develop" else null end)] | map(select(. != null))) as $pb
       | if ($pb | length) > 0 then {git: {protected_branches: $pb}} else {} end)' <<<"$FACTS"
}

case "$MODE" in
  facts) echo "$FACTS" ;;
  draft) draft ;;
  apply)
    [ $YES -eq 1 ] || { echo "Refusing to write without --yes. Review the draft first." >&2; exit 1; }
    WRITTEN='[]'
    mkdir -p .claude
    if [ ! -e .claude/magento-workflow.json ]; then draft >.claude/magento-workflow.json; WRITTEN='[".claude/magento-workflow.json"]'; fi
    T="$MAGE_ROOT/templates/project"
    for rel in .claude/settings.json CLAUDE.md .claude/magento-workflow.local.json.example .claude/mage/phases/README.md; do
      if [ -f "$T/$rel" ] && [ ! -e "$rel" ]; then
        if [ "$rel" = CLAUDE.md ] && [ "$(jq -r .claude_md <<<"$EXISTING")" != null ]; then continue; fi
        mkdir -p "$(dirname "$rel")"; cp "$T/$rel" "$rel"; WRITTEN="$(jq -c --arg r "$rel" '. + [$r]' <<<"$WRITTEN")"
      fi
    done
    ADD=""
    for l in .ai-workflow/ .claude/settings.local.json .claude/magento-workflow.local.json; do grep -qxF "$l" .gitignore 2>/dev/null || ADD="$ADD$l
"; done
    if [ -n "$ADD" ]; then
      printf '\n# Claude Code / AI workflow (local)\n%s' "$ADD" >>.gitignore
      WRITTEN="$(jq -c --arg r ".gitignore (+$(printf '%s' "$ADD" | tr '\n' ' ' | sed 's/ $//'))" '. + [$r]' <<<"$WRITTEN")"
    fi
    jq -n --argjson w "$WRITTEN" '{written: $w, skipped_existing: ([".claude/magento-workflow.json", ".claude/settings.json", "CLAUDE.md"] - [$w[] | select(startswith(".gitignore") | not)])}' ;;
esac
