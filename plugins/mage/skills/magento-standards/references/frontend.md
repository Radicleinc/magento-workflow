# Frontend: Luma, Hyvä, PWA / headless

Check `platform.frontend` in the project config first. Do not mix paradigms (no Knockout/RequireJS in Hyvä themes; no Alpine in Luma unless the project does so deliberately).

## Common (all themes)
- Layout XML for structure (`referenceBlock`, `referenceContainer`, `move`, `remove="true"`), never copy whole core layouts.
- Business logic in **ViewModels** (`<argument name="view_model" xsi:type="object">Vendor\Module\ViewModel\Thing</argument>`), not in templates or Block subclasses.
- Templates: `$escaper` (Magento ≥ 2.4) for every output — `escapeHtml`, `escapeHtmlAttr`, `escapeUrl`, `escapeJs`, `escapeCss`; `/** @var \Magento\Framework\Escaper $escaper */` docblock.
- Translatable strings `__('Text')` + i18n CSV. No inline styles/scripts that break CSP; use `$secureRenderer->renderTag()` for inline scripts (CSP whitelist) on 2.4+.
- Template overrides in themes: copy only what you change; keep a note of the core version copied from (upgrades).
- Private content on cacheable pages: customer-data sections (Luma `sections.xml`) / Hyvä `private-content-loaded` event; never server-render customer data into FPC pages.

## Luma / Blank (RequireJS, KnockoutJS, jQuery UI, LESS)
- Extend JS with **mixins** (`requirejs-config.js` `config.mixins`) instead of overriding files via `map`.
- UI components / `jsLayout` for checkout; `x-magento-init` / `data-mage-init` instead of inline `<script>require(...)`.
- LESS: `_extend.less` / `_module.less` in theme; variables over hardcoded colors.
- Static content: `setup:static-content:deploy` per locale/theme in production mode; clear `pub/static` + `var/view_preprocessed` in dev when debugging.

## Hyvä (Alpine.js, Tailwind CSS)
- Templates use Alpine components (`x-data="initThing()"` with a function defined in a `<script>` block rendered via the Hyvä pattern), Tailwind utility classes, `hyva_*` layout handles where applicable.
- Third-party Luma modules need **Hyvä compatibility modules** (`hyva-themes/magento2-*-compat`); check the compat module list before planning frontend work for extensions.
- Tailwind: run the theme's build (`npm --prefix app/design/frontend/Vendor/theme/web/tailwind run build-prod`) — purge content paths must include new templates/modules (`hyva-themes.json` / `tailwind.config.js` content).
- Avoid jQuery and RequireJS; use Hyvä utilities (`hyva.getFormKey()`, `hyva.getCookie`, `window.dispatchEvent` for section reload).
- Hyvä Checkout (Magewire/Livewire-style) and Hyvä React Checkout are different products — confirm which the project uses.
- Escaping in Alpine: avoid `x-html` with untrusted data; prefer `x-text`.

## PWA Studio / headless (Venia, Next.js, Vue Storefront, etc.)
- Backend work is GraphQL (see apis.md): schema BC is a contract with the frontend team.
- Use targetables / extension points (PWA Studio `intercept.js`) instead of forking Venia components.
- Cache: GraphQL GET + `@cache` identities for public queries; customer queries via POST/tokens.
- Coordinate releases: backend schema first (additive), frontend after.

## Accessibility & UX
- Semantic HTML, labels for inputs, keyboard navigation, focus states, ARIA only when needed; meet WCAG 2.1 AA where the client requires it.
