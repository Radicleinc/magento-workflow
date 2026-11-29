# Module structure, dependency injection, plugins, events

## Module skeleton
```
app/code/Vendor/Module/
  registration.php            ComponentRegistrar::register(MODULE, 'Vendor_Module', __DIR__)
  composer.json               name vendor/module-name, type magento2-module, autoload psr-4 + files registration.php
  etc/module.xml              <module name="Vendor_Module"> + <sequence> for every module whose config/classes you depend on
  etc/di.xml                  global DI; area overrides in etc/frontend|adminhtml|webapi_rest|webapi_soap|graphql|crontab/di.xml
  Api/ Api/Data/              service contracts (interfaces only)
  Model/ Model/ResourceModel/ implementations, resource models, collections
  Controller/ Block/ ViewModel/ Plugin/ Observer/ Cron/ Console/Command/ Setup/Patch/{Data,Schema}/
  view/{frontend,adminhtml,base}/{layout,templates,web,requirejs-config.js}
  i18n/en_US.csv  Test/Unit/  Test/Integration/  README.md
```
- `module.xml` has no `setup_version` for declarative-schema modules (Magento ≥ 2.3).
- `<sequence>` matters for config merge order and plugins/preferences overriding other modules — add it when you extend another module.
- Area-specific DI keeps frontend plugins out of admin/API and reduces compiled-DI size.

## Dependency injection
- Inject **interfaces** (`ProductRepositoryInterface`, `ScopeConfigInterface`, `SerializerInterface`, `LoggerInterface`).
- Non-injectable/runtime objects (entities, collections) → generated `...Factory` (`ProductInterfaceFactory`), never `new` for Magento objects.
- Expensive, conditionally-used dependencies → `<argument xsi:type="object">Vendor\Module\Model\Heavy\Proxy</argument>` (always for console commands' deps).
- Configure via `di.xml` arguments and `virtualType` rather than subclassing for configuration differences.
- Constructors: assign only. No I/O, no config reads, no DB calls in `__construct` (DI compilation/instantiation happens at unexpected times).
- `shared="false"` only when you truly need a fresh instance per injection.
- Never `ObjectManager::getInstance()` in application code. Acceptable only in: factories/proxies (generated), legacy BC constructors following core's own `?? ObjectManager` optional-argument pattern (document why), and integration tests.

## Plugins (interceptors)
- Order of preference: `after` (modify result) > `before` (modify arguments) > `around` (only to short-circuit or wrap with try/finally).
- `around` always calls `$proceed(...$args)` unless intentionally replacing behaviour (document); keep signature-compatible (`...$args` for variadic safety in upgrades).
- Target **public methods of interfaces/service contracts** where possible; the plugin then applies to all implementations and survives refactors.
- Cannot intercept: final classes/methods, private/protected methods, static methods, `__construct`, virtual types' methods directly (plugin the real class), objects created before Interception is bootstrapped.
- `sortOrder` matters when several plugins target the same method. Grep `di.xml` across `app/code` and `vendor` for the type before adding one; state ordering assumptions.
- Name plugins descriptively: `<plugin name="vendor_module_add_loyalty_points" type="Vendor\Module\Plugin\Quote\AddLoyaltyPoints"/>`.
- Plugins are hot paths (`ProductInterface::getPrice` runs thousands of times) — no I/O without caching.
- Disabling a third-party plugin: `<plugin name="their_name" disabled="true"/>` in your di.xml with sequence on their module — document in README.

## Preferences
- Last resort. A preference replaces the class for **everyone**; two modules preferring the same class conflict silently.
- Prefer on interfaces you own. Preference on a core class requires justification in the plan (risk: high) and an upgrade note.

## Events & observers
- Use when reacting to something without changing its result. Observer = thin adapter → delegate to an injected service.
- Choose area: `etc/events.xml` (global) vs `etc/frontend/events.xml` / `etc/adminhtml/events.xml`.
- Prefer specific events (`sales_order_place_after`, `checkout_cart_product_add_after`, model `*_save_after` with event prefix) over generic `model_save_after`.
- Heavy or remote work (ERP sync, email to third parties) → publish to a queue, don't do it in the observer.
- `*_save_after` runs inside the transaction; side effects that must only happen after commit → `*_save_commit_after` or a queue.
- Dispatch your own events for extensibility: `$this->eventManager->dispatch('vendor_module_thing_done', ['thing' => $thing])`, document in README.

## Console commands
- Register in `di.xml` `Magento\Framework\Console\CommandListInterface` → `commands` argument; inject heavy deps as Proxies.
- Return `Cli::RETURN_SUCCESS/FAILURE`; set area code inside `execute()` if needed (`State::setAreaCode` with try/catch).
