# Composer, Adobe Commerce Cloud, deployment, static content

## Composer
- Custom modules in `app/code` or as composer packages (path repo / private Packagist). Follow the project's choice.
- Dependency changes (`composer require/update/remove`) are approval-required: they change `composer.lock`, may pull new code into production, and must be justified in the plan (version constraint, license, maintenance status, Magento/PHP compatibility, Hyvä compat).
- Never run `composer update` unscoped; update only the named package(s) (`composer update vendor/package --with-dependencies`).
- Patches to vendor code: `cweagans/composer-patches` (or Cloud `m2-hotfixes/` / Quality Patches Tool `magento/quality-patches`) with a ticket reference and upstream issue link. Never edit `vendor/` directly.
- Commit `composer.lock`. `auth.json` with repo.magento.com keys is never committed.

## Deployment basics (any infrastructure)
Typical pipeline: `composer install --no-dev` → `setup:di:compile` → `setup:static-content:deploy <locales> -t <themes>` (build phase) →
maintenance on (if needed) → `setup:upgrade --keep-generated` → `app:config:import` → cache flush → maintenance off → reindex/queue checks.
Developers must state in the PR when a change needs:
- `setup:upgrade` (schema/patch/module.xml changes) — may need maintenance mode if schema changes are large;
- DI compile (constructor/di.xml/plugin changes) — build fails on DI errors, so run `setup:di:compile` locally for DI changes;
- static content (templates, JS, CSS, LESS, Tailwind, translations);
- config import (`config.php` changes) or new env-specific config (who sets it, in which environments);
- reindex / new cron jobs / new consumers / new cache types;
- ordering constraints with other releases or external systems.
Zero-downtime: avoid destructive schema changes in the same release as code that depends on them (expand → migrate → contract).

## Adobe Commerce Cloud
- `.magento.app.yaml` (PHP version, extensions, hooks build/deploy/post_deploy, crons, mounts), `.magento/services.yaml` (MySQL/MariaDB, Redis/Valkey, OpenSearch, RabbitMQ versions), `.magento/routes.yaml`, `.magento.env.yaml` (ece-tools stage variables: `SCD_STRATEGY`, `SCD_MATRIX`, `CRON_CONSUMERS_RUNNER`, `CLEAN_STATIC_FILES`, `REDIS_BACKEND`, etc.).
- These files are **high risk**: they change infrastructure on push to the environment. AI may draft changes; humans review and deploy.
- Environment variables (`CONFIG__DEFAULT__PATH__TO__VALUE`, `env:` vars) are set by humans in the Cloud console/CLI — never by AI.
- Pushing to a Cloud integration branch triggers a build/deploy — the AI workflow never pushes to Cloud remotes and never runs `magento-cloud` deploy/merge/sync commands (hooks deny them).
- Static content: prefer generating in the build phase (`SCD_ON_DEMAND` off, `SCD_STRATEGY: compact` per project).
- Use `ece-tools` docker / Cloud Docker for local parity when the project uses it; Fastly VCL snippets are deployed via admin/API by humans.
- Quality Patches: `vendor/bin/magento-patches status|apply` through `QUALITY_PATCHES` in `.magento.env.yaml`.

## Other infrastructure
- Deployer/Capistrano/custom CI: the project config `deployment.notes` explains the process; follow it.
- Kubernetes/containers: image build includes compile + static; config via env vars/secrets managers — never in repo.
