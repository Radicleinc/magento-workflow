# Acme project review rules (extends company review)

- Loyalty points must always be computed from the **base** subtotal excluding tax and shipping.
- Any new config path under `acme_loyalty/*` needs a default in `etc/config.xml` and a row in the module README table.
- Customer group IDs must never be hardcoded in PHP; they come from configuration.
- `anonymous` webapi routes are only allowed for Acme_StoreLocator read endpoints.
