# Customer, order, quote, checkout, payment, shipping, tax

These areas are **high risk by default** (classify-risk.sh treats Checkout/Payment paths as high).

## Customer
- Use `CustomerRepositoryInterface`, `AccountManagementInterface` (password, confirmation), `AddressRepositoryInterface`.
- Customer attributes via data patch + `used_in_forms`; GDPR: personal data must be exportable/erasable — note new PII fields.
- Never expose other customers' data: always derive customer ID from session/context/token, never from request params.
- Customer group / website sharing scope affects lookups (`customer/account_share/scope`).

## Quote & checkout
- Quote changes through `CartRepositoryInterface`, `CartManagementInterface`, `ShippingInformationManagementInterface`, totals collectors (`etc/sales.xml`).
- Custom totals: collector class + `sales.xml` with `sort_order`; must be correct for multi-currency (base vs store amounts) and re-collect safely.
- Luma checkout is KnockoutJS (layout `checkout_index_index.xml`, `jsLayout`, mixins); Hyvä checkout (Hyvä Checkout / React Checkout) has its own extension model — check project frontend before planning.
- Never trust client-submitted prices/totals; recompute server-side.
- Persist extra checkout fields via extension attributes on quote/order + `fieldset.xml` / plugins to copy quote → order.
- Test: guest + logged-in, multi-address if enabled, coupon, free shipping, zero-total, multiple currencies/stores.

## Orders
- `OrderRepositoryInterface`, `OrderManagementInterface`; state vs status (custom statuses assigned to states via patch).
- Invoices/credit memos/shipments via service classes (`InvoiceOrderInterface`, `ShipOrderInterface`, `RefundOrderInterface`) — not by manipulating models.
- Order placement observers (`sales_order_place_after`, `checkout_submit_all_after`) must be fast and failure-tolerant; ERP export goes async.
- Grids: `sales_order_grid` is async-indexed when `dev/grid/async_indexing` is on — add columns via `di.xml` grid config.

## Payment
- Use the **Payment Gateway** framework (`Magento\Payment\Gateway`: command pool, request builders, transfer factory, client, response handlers, validators) — not the deprecated `AbstractMethod`.
- PCI: never store/log PAN, CVV, full track data; prefer hosted fields/tokenization by the PSP; keep the store out of PCI scope where possible.
- Webhooks/IPN: verify signatures, handle replay/idempotency (store processed event IDs), respond fast, process async, reconcile.
- Amounts: use base vs order currency correctly; decimals per currency; refunds partial/full; void vs refund semantics.
- Config secrets encrypted; sandbox/live mode switch; test in sandbox only.

## Shipping
- Carrier: extend `AbstractCarrier` + `CarrierInterface`, `collectRates(RateRequest)`, `etc/config.xml` defaults, `system.xml` under `carriers/`.
- External rate APIs: timeouts, caching per request signature, graceful failure (hide method, don't break checkout), log without PII.
- MSI (Inventory) projects: source selection, stock per website — check if MSI modules are enabled (project config).

## Tax & pricing
- Price display/calculation depend on tax config (incl/excl, cross-border trade, catalog prices include tax). Don't compute tax manually; use totals/tax services.
- Catalog price rules and cart rules interact; indexer `catalogrule_rule`/`catalogrule_product` must be considered.
