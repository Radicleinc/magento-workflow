# Data layer: service contracts, repositories, EAV, schema, patches

## Service contracts
- `Api/Data/ThingInterface` (getters/setters, constants for field names, `ExtensionAttributesInterface` support via `getExtensionAttributes()`).
- `Api/ThingRepositoryInterface`: `save(ThingInterface)`, `getById(int)`, `getList(SearchCriteriaInterface): ThingSearchResultsInterface`, `delete`, `deleteById`.
- Map interfaces in `di.xml` `<preference for="...Interface" type="...Model"/>`.
- Repositories throw `NoSuchEntityException`, `CouldNotSaveException`, `CouldNotDeleteException` with localized messages; wrap lower-level exceptions, keep the previous exception.
- `getList` uses `CollectionProcessorInterface` (filters, sorting, pagination) — never hand-built WHERE from user input.
- Extend core entities with **extension attributes** (`etc/extension_attributes.xml`) + plugins on repository `get/getList/save` to load/persist, rather than adding columns to core tables.
- Data interfaces exposed via REST must have full docblock types (`@return string|null`) — the webapi serializer reflects on them.

## Models, resource models, collections
- Model `_construct()` → `$this->_init(ResourceModel::class)`; resource model `_init('table', 'entity_id')`.
- Don't call deprecated `$model->load()/save()`; use the resource model or repository.
- Collections: `addFieldToSelect([...])`, `setPageSize()`, iterate with `->getIterator()` or batches (`setCurPage` loop / `Magento\Framework\Model\ResourceModel\Iterator`) for large sets. Never `->load()` a full catalog.
- Raw SQL via `$connection->select()` with bound params (`->where('sku = ?', $sku)`), `insertOnDuplicate`, `insertMultiple` for bulk. Never interpolate.
- Transactions: `$connection->beginTransaction()` / commit / rollBack in try/catch; keep them short.

## EAV
- Entities: catalog_product, catalog_category, customer, customer_address (orders/quotes are flat).
- Create/modify attributes in **data patches** using `EavSetupFactory` / `CustomerSetupFactory`; specify scope (global/website/store), `used_in_product_listing`, `is_filterable`, `visible_on_front`, backend type, source/backend models.
- Adding attributes used in listings increases flat/index sizes — note indexer impact. Customer attributes need `used_in_forms`.
- Prefer `ProductRepositoryInterface` + `getCustomAttribute()`; avoid `getData('attr')` on partially loaded entities.
- Select only needed attributes in collections (`addAttributeToSelect(['name','price'])`, not `*`).

## Declarative schema (`etc/db_schema.xml`)
- Define tables/columns/indexes/constraints declaratively; generate whitelist:
  `bin/magento setup:db-declaration:generate-whitelist --module-name=Vendor_Module` → commit `etc/db_schema_whitelist.json`.
- Columns: explicit `nullable`, `default`, `unsigned`, `identity`, `length`/`precision`/`scale`, `comment`.
- Foreign keys with explicit `onDelete` (CASCADE / SET NULL / NO ACTION) — reason about deletion of parent rows.
- Indexes for every new filter/join/sort column used at scale; `fulltext` only when justified.
- Renames: use `onCreate="migrateDataFrom(old_column)"` / table rename via `onCreate="migrateDataFromAnotherTable(old)"`; never drop and re-add with data loss.
- Removing a column/table is destructive — high risk; requires backup/rollback plan and usually a two-release migration.
- Large tables (sales_order, quote, catalog_product_entity_*): ALTER may lock — plan maintenance window or online schema change; note in plan.
- Test with `bin/magento setup:db-schema:upgrade --dry-run=1` and `setup:upgrade --dry-run` where available.

## Patches (`Setup/Patch/Data`, `Setup/Patch/Schema`)
- Implement `DataPatchInterface` (`apply()`, `getDependencies()`, `getAliases()`); optional `PatchRevertableInterface::revert()`.
- **Idempotent**: check before insert/update (attribute exists? config value set?) — patches may re-run on fresh installs and must not break.
- Never modify a patch that has been applied in any shared environment; add a new patch.
- Declare dependencies on other patches explicitly; avoid relying on alphabetical order.
- Use `ModuleDataSetupInterface::startSetup()/endSetup()`; keep patches fast; big data migrations → batched CLI command or async.
- Do not write environment-specific values (URLs, keys) in patches; use `config.xml` defaults or `env.php`/`config.php` via deployment.
- Legacy `InstallSchema/UpgradeSchema/InstallData/UpgradeData`: leave existing ones alone; new changes go to declarative schema/patches.
