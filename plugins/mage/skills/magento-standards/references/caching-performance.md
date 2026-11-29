# Indexers, caching, performance, search infrastructure

## Indexers
- Custom indexer: `etc/indexer.xml` + `etc/mview.xml` (subscriptions to source tables) + `ActionInterface` implementing `executeFull/executeList/executeRow`.
- Production mode is **Update by Schedule** (mview + cron `indexer_update_all_views`); code must not assume realtime reindex.
- Never call full reindex in request/observer code. For targeted updates use the indexer's `reindexRow/List` via `IndexerRegistry`, respecting `isScheduled()`.
- Changes affecting price/stock/category/search attributes → document required reindex in deployment notes (`indexer:reindex <id>`).
- Avoid triggers on huge tables without need (mview adds triggers per subscribed table).

## Cache layers
| Layer | Tooling | Developer rule |
|---|---|---|
| Config/layout/block/collections cache | Redis/Valkey (cache backend) | Use `CacheInterface` with tags; clean by tag, never `cache:flush` in code |
| Full page cache | Built-in, Varnish, Fastly (Cloud) | Pages are cached per vary-context; private data via customer-data sections (Luma) or Hyvä section data |
| Block HTML cache | `cache_lifetime`, `getCacheKeyInfo`, `getIdentities` | Include store, currency, customer group where output depends on them |
| GraphQL cache | `@cache(cacheIdentity: ...)` in schema, `IdentityInterface` | Resolvers returning customer data must not be cacheable |
| Opcache / static | deploy pipeline | — |

- Custom cache type: `etc/cache.xml` + class extending `TagScope`; namespaced tag.
- Entity changes must invalidate the right tags: models implementing `IdentityInterface` (`getIdentities()` returns `['vendor_thing_' . $id]`) so FPC/Varnish purge works.
- `cacheable="false"` on any layout block makes the **whole page** uncacheable — forbidden on catalog/CMS pages; use private content instead.
- Never read session/customer in blocks rendered into cacheable pages; it leaks data between users.
- Cache keys must include every dimension that changes output (store, currency, customer group, theme, locale).

## Performance rules
- No repository/collection calls inside loops (N+1). Batch load (`getList` with `in` filter, `addIdFilter`), or index by ID once.
- Select only needed columns/attributes; paginate admin grids and APIs; cap page size.
- Avoid `around` plugins on hot methods (price, stock, product getters, layout rendering).
- Use `ScopeConfigInterface::getValue` (cached) instead of loading config collections.
- Heavy operations (exports, ERP sync, image processing, emails) → async (message queue / cron), not in checkout/request.
- Watch DB: add indexes for new WHERE/ORDER BY/JOIN columns; `EXPLAIN` suspicious queries; avoid `LIKE '%x%'` on big tables.
- External calls: timeouts (connect ≤ 5s, total ≤ 10–30s), retries with backoff in async contexts only, circuit-break on repeated failure; never block checkout on optional services.
- Frontend: defer non-critical JS, avoid extra RequireJS modules on every page (Luma); keep Alpine components small (Hyvä); optimize images.
- Measure: profile with Blackfire/New Relic (Cloud) or Xdebug profiler locally; report numbers in perf PRs (before/after).

## Search (OpenSearch / Elasticsearch)
- Magento 2.4.x requires OpenSearch or Elasticsearch (version depends on Magento release; check the project config).
- Searchable attribute changes need `catalogsearch_fulltext` reindex. Custom search requests: `etc/search_request.xml`.
- Don't query the search engine directly from frontend code; use Magento search APIs / GraphQL `products(search:)`.
- Live Search (Adobe SaaS) projects: catalog sync via SaaS exporter; respect its data-export indexers.

## Redis / Valkey
- Separate databases/instances for cache, FPC and sessions (configured in env.php — read via deployment docs, not by opening env.php).
- Don't store large blobs in session; session locking makes long requests serialize.
