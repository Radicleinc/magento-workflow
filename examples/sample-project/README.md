# Sample project: `acme/store` (skeleton)

A deliberately small, Magento-shaped repository used by the workflow's validation suite and demo. It is **not** an
installable Magento instance: `vendor/` is absent (no repo.magento.com access in CI), `bin/magento` is a stub, and
`app/etc/env.php` / `.env` contain **fake** secrets so tests can prove they are never read.

What it contains: composer metadata for Magento Open Source 2.4.7-p3 + Hyvä, a Warden dev environment, two custom
modules (`Acme_Loyalty`, `Acme_StoreLocator` with declarative schema and a REST route), a Hyvä child theme, a PHPUnit
config + unit test, a GitHub Actions QA workflow, a Deployer recipe, project review rules, and a plain-PHP smoke gate
(`dev/tools/smoke-loyalty.php`) that can run without vendor/.

The demo in `../demo/` copies this into a temp directory, initialises git, onboards it and runs ticket ACME-142.
