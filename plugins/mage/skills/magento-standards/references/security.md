# Security (mandatory — projects may tighten, never relax)

| Risk | Magento rule |
|---|---|
| SQL injection | `Select` builder with `?` placeholders / `quoteInto`; never concatenate request data; `CollectionProcessor` for filters; whitelist sort fields. |
| XSS | Escape every output by context: `escapeHtml` (text), `escapeHtmlAttr` (attributes), `escapeUrl` (href/src), `escapeJs` (JS strings), `escapeCss`. Allow-list tags only via `escapeHtml($s, ['b','i'])`. Alpine `x-text` not `x-html`; KO `text` not `html`. Email templates: `{{var}}` (escaped) not `|raw`. |
| CSRF | Frontend POST controllers implement `HttpPostActionInterface`; form key validated by default — do not add `CsrfAwareActionInterface` exemptions except for verified webhooks (signature check). |
| AuthZ / IDOR | Admin: `ADMIN_RESOURCE`. REST: ACL resource or `self` with forced `%customer_id%`. GraphQL: check customer context and ownership. Never accept customer/order/quote IDs from the client without ownership check; use masked quote IDs. |
| AuthN | Don't build custom login/token flows; use Magento customer/admin/integration tokens (OAuth/JWT per version). Admin 2FA stays enabled. |
| Sensitive data | No PII, passwords, tokens, PAN/CVV in logs, exceptions, URLs, or analytics. Mask in logs (`****1234`). Encrypt secrets with `EncryptorInterface` / Encrypted backend model. GDPR: new PII fields documented for export/erasure. |
| Secrets | Never in code, config.xml defaults, patches, fixtures, or commits. Read from config (encrypted) or env. Rotate if exposed. |
| Deserialization | No `unserialize` on untrusted data; use `SerializerInterface` (JSON). Watch `phar://` in file paths. |
| File upload | `Magento\MediaStorage\Model\File\Uploader` with allowed extensions + mime validation; store outside webroot or in non-executable media path; random filenames; size limits. |
| Path traversal | Normalize & validate paths; use `Filesystem` directory read/write interfaces (`getRelativePath`, `isExist`) scoped to a directory. |
| SSRF | Allow-list hosts for user-provided URLs; block internal ranges; timeouts; TLS verification on. |
| Command injection | Avoid `exec/shell_exec/system/proc_open`; if unavoidable, `escapeshellarg` + fixed binary + allow-listed args. |
| Crypto | `random_bytes`/`Random::getRandomString` for tokens; `hash_equals` for comparisons; no md5/sha1 for security; password hashing via Magento's Encryptor. |
| Open redirect | Validate redirect targets with `Magento\Framework\Url\Validator`/`UrlInterface::isOwnOriginUrl` or `_redirect` with internal paths only. |
| Clickjacking/CSP | Keep `Magento_Csp` policies; add whitelisted hosts in `csp_whitelist.xml` only for required third parties; no `unsafe-inline` additions. |
| Dependencies | New packages: maintained, license OK, no known CVEs (`composer audit`), pinned constraints. |
| Rate limiting / abuse | Public endpoints (forms, APIs, GraphQL mutations) consider captcha/reCAPTCHA, rate limits, and enumeration (don't reveal whether an email exists). |
| Business logic | Server-side price/qty/discount validation; negative and zero values; concurrency on stock/coupon/gift-card balances. |

## Logging rules
- Log identifiers (order increment ID, customer ID) not personal data (names, emails, addresses, phone, IP unless justified).
- Never log request/response bodies of payment or auth calls without redaction.

## Reporting
Security findings in review use CWE ids where applicable and an exploit path. Critical/High block the PR.
Suspected vulnerabilities in third-party/core code: report to the tech lead (responsible disclosure), don't publish details in PRs of client repos.
