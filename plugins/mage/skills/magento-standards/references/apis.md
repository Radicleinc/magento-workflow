# REST and GraphQL APIs

## REST (webapi.xml)
```xml
<route url="/V1/vendor-things/:thingId" method="GET">
    <service class="Vendor\Module\Api\ThingRepositoryInterface" method="getById"/>
    <resources><resource ref="Vendor_Module::thing_read"/></resources>
</route>
```
- Expose **service contracts** only; the interface docblocks define the schema (`@param int $thingId`, `@return \Vendor\Module\Api\Data\ThingInterface`).
- Resources: an ACL resource from your `acl.xml` for admin/integration access; `self` for the logged-in customer's own data (with `<data><parameter name="customerId" force="true">%customer_id%</parameter></data>` to prevent IDOR); `anonymous` only for genuinely public data — justify in the plan.
- Validate input in the service (types are enforced by the serializer, business rules are not). Return `LocalizedException`/`InputException` for 400s, `NoSuchEntityException` for 404, `AuthorizationException` for 403.
- Pagination via `SearchCriteriaInterface`; cap `pageSize`.
- Async variants (`/async/V1`, `/async/bulk/V1`) exist automatically for routes; consider load.
- **Backward compatibility:** never remove/rename routes, fields, or change types in existing versions; add optional fields; new behaviour → new route or `V2`. Document changes for integrators.

## GraphQL (etc/schema.graphqls)
- Extend, don't redefine: `type Query { vendorThing(id: Int!): VendorThing @resolver(class: "Vendor\\Module\\Model\\Resolver\\Thing") @doc(description: "...") @cache(cacheIdentity: "Vendor\\Module\\Model\\Resolver\\Thing\\Identity") }`.
- Resolvers implement `ResolverInterface` (or `BatchResolverInterface`/`BatchServiceContractResolverInterface` to avoid N+1 on nested fields).
- Validate `$args` (throw `GraphQlInputException`); authorization: check `$context->getExtensionAttributes()->getIsCustomer()` and ownership of requested entities (throw `GraphQlAuthorizationException`); never trust IDs from the client — prefer `cart_id` masked IDs / customer context.
- Store scope: use `$context->getExtensionAttributes()->getStore()`.
- Cache: public data → `@cache` with identity class returning tags; customer-specific data → no `@cache` (or `cacheable: false`), otherwise data leaks via Varnish/Fastly.
- Mutations: return the modified object; idempotency where possible; error messages must not leak internals.
- **BC:** don't remove fields/types, don't change nullability from nullable to non-null in outputs, don't add required args to existing fields. Deprecate with `@deprecated(reason: "...")` and keep working.
- PWA/headless storefronts depend on schema — coordinate with frontend owners for any change.

## Testing APIs
- api-functional: `Magento\TestFramework\TestCase\WebapiAbstract` (REST) / `GraphQlAbstract` (GraphQL) with fixtures, including unauthenticated/unauthorized cases.
- If the project can't run api-functional tests, add unit tests for the service/resolver and document manual checks (curl / GraphQL query with expected response) in the PR.
