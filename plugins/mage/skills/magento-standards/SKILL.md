---
name: magento-standards
description: Company Magento 2 / Adobe Commerce engineering standards and anti-patterns - module structure, DI, plugins, observers, service contracts, EAV, declarative schema and patches, indexers, caching, cron, queues, REST, GraphQL, admin config, ACL, checkout, payment, shipping, Luma/Hyvä/PWA frontend, composer, Adobe Commerce Cloud, deployment, security, testing. Load when writing, planning or reviewing Magento code.
user-invocable: false
---

# Magento engineering standards (company baseline)

These are the company defaults. A project's CLAUDE.md / `.claude/magento-workflow.json` may add stricter rules or
document deviations (e.g. legacy code style). Mandatory security rules cannot be relaxed by projects.

Read only the references relevant to the task (they are in `references/` next to this file):

| Topic | File |
|---|---|
| General development, Git, docs, AI usage, approvals (company Layer A) | `references/company-standards.md` |
| Module structure, DI, plugins, preferences, events & observers | `references/module-structure-di.md` |
| Service contracts, repositories, EAV, declarative schema, patches | `references/data-layer.md` |
| Indexers, caching (incl. FPC/Varnish/Fastly), performance, search | `references/caching-performance.md` |
| Cron, message queues, consumers, async operations | `references/async-cron-queues.md` |
| REST and GraphQL APIs, backward compatibility | `references/apis.md` |
| Admin configuration, ACL, admin UI | `references/admin-acl-config.md` |
| Customer, order, quote, checkout, payment, shipping, tax | `references/commerce-domains.md` |
| Frontend: Luma (RequireJS/KO), Hyvä (Alpine/Tailwind), PWA/headless | `references/frontend.md` |
| Composer, Adobe Commerce Cloud, deployment, static content | `references/deployment-cloud.md` |
| Security (OWASP mapped to Magento) | `references/security.md` |
| Testing strategy and patterns | `references/testing.md` |
| Common anti-patterns with fixes (review checklist) | `references/anti-patterns.md` |

## The ten rules that catch most problems
1. No core/vendor edits; choose the least invasive extension point (config > layout/ViewModel > observer > after/before plugin > around plugin > preference).
2. Constructor DI on interfaces; no ObjectManager; factories for runtime objects; proxies for expensive, rarely used deps.
3. Service contracts (`Api/`, `Api/Data/`) for anything consumed across modules or exposed via API.
4. Declarative schema + whitelist; data via idempotent patches; never edit applied patches — add new ones.
5. No queries in loops; select only needed fields; paginate; push heavy work to queues/cron.
6. Correct cache identities/tags; never put customer/session data in cacheable output.
7. Escape every output with the right context method; validate every input; ACL on every admin/API resource; form key on POST.
8. Never log PII, secrets, or payment data; secrets in config use `Magento\Config\Model\Config\Backend\Encrypted`.
9. Keep public APIs backward compatible or version them; document breaks in the plan and PR.
10. Every behaviour change ships with tests the project can run, and the evidence is real.
