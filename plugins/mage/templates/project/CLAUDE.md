# {Project name} — Claude Code project instructions

This project uses the company Magento AI workflow (`mage` plugin). Company rules are injected automatically at session
start and are mandatory. This file adds **project-specific** context only. Keep it short (< 150 lines); put structured
settings in `.claude/magento-workflow.json`.

## What this store is
{2–4 lines: client, business model (B2C/B2B), markets/stores/websites, critical revenue paths.}

## Architecture notes
- Custom code lives in `app/code/{Vendor}/`. Module boundaries: {e.g. Vendor_Catalog*, Vendor_Checkout*, Vendor_Erp*}.
- {Patterns used: service contracts everywhere / ViewModels for frontend / integration layer in Vendor_Integration*}.
- {Known legacy areas and how to treat them (do not refactor unless ticket says so).}

## Local environment
- Run PHP/Magento commands through: `{exec prefix, e.g. warden env exec -T php-fpm}`.
- Base URL: {https://app.project.test/} — admin path in the team wiki (do not read env.php).
- Test DB for integration tests: {configured / not configured}.

## Project conventions (deviations from company defaults)
- {e.g. strict_types required in all new files}
- {e.g. Hyvä theme `Vendor/default`; Tailwind build command ...}
- {e.g. branch base is `develop`; set MAGE_BASE_BRANCH=origin/develop}

## Integrations (no secrets here)
- {ERP name}: module `Vendor_Erp`, async via queue `vendor.erp.order.export`, sandbox only in dev.
- {Payment provider}: module, hosted fields, webhooks at {route}.

## Do not touch without the tech lead
- {e.g. Vendor_Pricing price calculation, custom checkout totals, tax overrides}
