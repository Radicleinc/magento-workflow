# Testing strategy and patterns

## Which test where
| Change | Primary test | Notes |
|---|---|---|
| Service/model logic, plugin, observer, resolver, ViewModel | Unit (`Test/Unit`) | `createMock()` interfaces; no ObjectManager; one behaviour per test method |
| Repository, resource model, collection, schema, data patch, DI wiring | Integration (`Test/Integration`) | `@magentoDbIsolation enabled`, `@magentoAppArea`, `@magentoDataFixture`/`DataFixture` attributes (2.4.5+), `@magentoConfigFixture` |
| REST endpoint | api-functional `WebapiAbstract` | include 401/403 cases |
| GraphQL | api-functional `GraphQlAbstract` | customer token header; cache behaviour |
| Admin/storefront flow | MFTF / Playwright / Cypress if project has it: **one test per user flow**, covering all the criteria of that journey | otherwise manual QA steps in PR |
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

## When each kind of test is written and run
| Phase | Tests | Gates |
|---|---|---|
| `/mage:implement` | unit tests, with the code they cover | fast check (not evidence) |
| `/mage:test` (before review) | missing unit tests, negative cases; slow criteria are marked deferred | fast tier: static gates, unit, build |
| `/mage:verify` (once, after review) | browser tests per flow, integration, API | everything; unchanged passed gates are reused |

- Prove each criterion at the lowest level that can prove it. A criterion covered by a unit test does not also get a browser test.
- A gate runs the tests of the change (the changed modules' `Test/Unit`, `Test/Integration`, `Test/Api`; the changed browser specs).
  Whole-suite regression is CI's job.
- Test data comes from fixtures (`testing.fixtures.setup`, Magento data fixtures, mocks). Never edit the development database by hand
  to make a test pass, and never repair the environment from a test phase.

## Evidence
- `run-gates.sh` is the only source of truth for "passed". It records command, exit code, duration, and raw logs per gate.
- A gate reported as "reused" passed earlier on the same command and inputs; the report gives the time of the real run.
- If the environment can't run something (no DB, no Docker), report it as NOT RUN with the reason and provide manual verification steps.
