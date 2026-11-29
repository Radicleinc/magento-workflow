# Magento anti-patterns → what to do instead (review checklist)

| # | Anti-pattern | Why it hurts | Do instead |
|---|---|---|---|
| 1 | Editing `vendor/` or core files | Lost on composer install; unreviewable | Plugin / observer / preference / composer patch |
| 2 | `ObjectManager::getInstance()` | Hidden deps, untestable, breaks DI compile insight | Constructor injection; factories; proxies |
| 3 | Preference on core class for a small change | Conflicts with other modules; upgrade breakage | after/before plugin on the interface method |
| 4 | `around` plugin that only modifies the result | Extra stack frames on hot path; easy to forget `$proceed` | `after` plugin |
| 5 | Business logic in templates/controllers/observers | Untestable, duplicated | Service class + ViewModel / thin controller |
| 6 | `$model->load($id)` / `->save()` (deprecated) | Bypasses repositories/plugins | Repository or resource model |
| 7 | Loading collections/repositories inside loops | N+1 queries; slow pages | Batch load by IDs; index results |
| 8 | `addAttributeToSelect('*')` / full collection loads | Memory, slow queries | Select needed attributes; paginate |
| 9 | Raw SQL with concatenated input | SQL injection | Select builder with bound params |
| 10 | `cacheable="false"` on storefront layout | Disables FPC for whole page | Private content / customer sections |
| 11 | Session/customer data in cached blocks | Data leaks between customers | Customer-data sections; no-cache only in private blocks |
| 12 | Full reindex / cache flush in code | Production outages | Targeted reindex respecting schedule; tag-based clean |
| 13 | InstallSchema/UpgradeData for new work | Version-number hell | Declarative schema + patches |
| 14 | Editing an already-applied patch | Never re-runs; environments diverge | New patch |
| 15 | Hardcoded store IDs, URLs, emails, credentials | Breaks multi-store / envs; secret leakage | Config with scope; env-specific config |
| 16 | Synchronous ERP/API calls on checkout | Checkout fails when third party is slow | Queue + consumer; timeouts; graceful degradation |
| 17 | `catch (\Exception $e) {}` | Silent failures | Catch specific exceptions; log with context; rethrow/translate |
| 18 | Logging full request/customer payloads | PII/PCI violations | Log IDs; redact |
| 19 | Unescaped template output / `x-html` / KO `html` | XSS | `$escaper->escape*`, `x-text`, KO `text` |
| 20 | `anonymous` webapi resource for convenience | Data exposure | ACL resource or `self` with forced customer id |
| 21 | Copying whole core templates/layouts into theme | Upgrade drift | Override minimal blocks; layout instructions |
| 22 | RequireJS `map` overrides of core JS | Breaks other customizations | Mixins |
| 23 | jQuery/RequireJS in Hyvä themes | Defeats Hyvä performance; may not load | Alpine.js + Hyvä utilities / compat modules |
| 24 | Unscoped `composer update` | Pulls untested versions | Update named packages; review lock diff |
| 25 | Heavy constructors (I/O in `__construct`) | Slow DI, side effects at compile | Lazy load in methods; proxies |
| 26 | Global `events.xml` for frontend-only logic | Runs in admin/API/cron too | Area-specific events.xml |
| 27 | Ignoring multi-currency / base vs store amounts | Wrong totals | Use base_* fields consistently; price currency services |
| 28 | Cron jobs without locking or batching | Overlaps, timeouts | Lock manager; batches; separate cron group |
| 29 | Tests asserting nothing / testing mocks | False confidence | Assert behaviour and outputs |
| 30 | Drive-by reformatting in feature PRs | Noisy diffs, hidden changes | Separate chore PR |
