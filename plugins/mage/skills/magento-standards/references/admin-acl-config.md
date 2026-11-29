# Admin configuration, ACL, admin UI

## System configuration
- `etc/adminhtml/system.xml`: section/group/field with `showInDefault/showInWebsite/showInStore` reflecting real scope; `translate="label comment"`.
- Defaults in `etc/config.xml`. Read via `ScopeConfigInterface::getValue($path, ScopeInterface::SCOPE_STORE, $storeId)` — always pass the right scope.
- Encapsulate config reads in a `Model/Config` class with typed getters (one place for paths).
- Secrets (API keys): `<backend_model>Magento\Config\Model\Config\Backend\Encrypted</backend_model>` + `type="obscure"` and in `di.xml` mark the path sensitive (`Magento\Config\Model\Config\TypePool` `sensitive` argument) so it isn't exported to `config.php`.
- Environment-specific values (URLs, credentials) are set per environment (`env.php`, Cloud env vars `CONFIG__DEFAULT__...`), not in patches or `config.php`.
- Pipeline deployments: shared config in `app/etc/config.php` (`app:config:dump` selectively), applied via `app:config:import`. Know which paths the project locks.

## ACL
- `etc/acl.xml` resources under `Magento_Backend::admin`; granular: view vs manage (`Vendor_Module::thing`, `Vendor_Module::thing_save`).
- Admin controllers: `const ADMIN_RESOURCE = 'Vendor_Module::thing_save';` per action (not one resource for everything).
- Menu (`etc/adminhtml/menu.xml`) and config sections (`<resource>` in system.xml) reference ACL resources.
- REST routes reference ACL resources (see apis.md). New resources must be granted to integration/admin roles — mention in deployment notes.

## Admin controllers & UI
- Extend `Magento\Backend\App\Action`; implement `HttpPostActionInterface`/`HttpGetActionInterface` explicitly.
- Form key validated automatically for admin POST; never disable. Mass actions via `Magento\Ui\Component\MassAction\Filter`.
- UI components (listing/form XML) with data providers; avoid loading full collections; add filters/indexes for grid columns.
- Escape grid column renderers; user-supplied content in admin can be stored XSS against admins.
