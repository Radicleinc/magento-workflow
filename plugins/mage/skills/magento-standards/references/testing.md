# Testing strategy and patterns

## Which test where
| Change | Primary test | Notes |
|---|---|---|
| Service/model logic, plugin, observer, resolver, ViewModel | Unit (`Test/Unit`) | `createMock()` interfaces; no ObjectManager; one behaviour per test method |
| Repository, resource model, collection, schema, data patch, DI wiring | Integration (`Test/Integration`) | `@magentoDbIsolation enabled`, `@magentoAppArea`, `@magentoDataFixture`/`DataFixture` attributes (2.4.5+), `@magentoConfigFixture` |
| REST endpoint | api-functional `WebapiAbstract` | include 401/403 cases |
| GraphQL | api-functional `GraphQlAbstract` | customer token header; cache behaviour |
| Admin/storefront flow | MFTF / Playwright / Cypress if project has it | otherwise manual QA steps in PR |
| Hyvä/Luma JS | project JS tests (Jest) if present | otherwise manual |
| Static | phpcs Magento2, phpstan (bitexpert/phpstan-magento for magic methods/factories), php -l | via run-gates.sh |

## Unit test conventions
- Namespace `Vendor\Module\Test\Unit\...` mirroring the class; class `final` optional; `setUp(): void` builds SUT with mocks.
- Mock interfaces, not concrete Magento classes; for generated factories use `getMockBuilder(ThingFactory::class)->disableOriginalConstructor()->onlyMethods(['create'])`.
- Assert behaviour (return values, calls with arguments), not implementation trivia. Data providers for input variations.
- Name: `testReturnsZeroPointsWhenCustomerIsGuest()`.
- No real I/O, no network, no sleeps. Fast (< 100 ms each).

## Integration tests
- Need a dedicated test DB configured in `dev/tests/integration/etc/install-config-mysql.php` (projects often lack this — onboarding records it).
- Expensive; target critical persistence and wiring paths. Use fixtures; clean up via DB isolation.

## Regression
- Bug fixes include a test that fails before the fix (state this in the PR: "verified failing before fix" only if you actually ran it).
- When touching shared hot paths (checkout totals, price), run the module's whole unit suite and relevant integration tests.

## Evidence
- `run-gates.sh` is the only source of truth for "passed". It records command, exit code, duration, and raw logs per gate.
- If the environment can't run something (no DB, no Docker), report it as NOT RUN with the reason and provide manual verification steps.
