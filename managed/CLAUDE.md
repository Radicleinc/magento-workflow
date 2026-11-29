# Organisation-wide instructions (managed)

Deployed by IT to the managed CLAUDE.md location on every developer machine. Keep this short; the detailed
Magento standard ships in the `mage` plugin and is injected when the plugin is enabled for a project.

- Client code and data are confidential. Do not send them to any service other than the approved Claude Code setup.
  Do not add MCP servers or external tools to a client project without the project lead's approval.
- Never read or output secrets (env files, auth.json, keys, tokens). Never deploy, merge PRs, or touch production systems.
- Magento / Adobe Commerce repositories must use the company `mage` plugin (`mage@company-engineering-v1`).
  If a Magento repository has no `.claude/magento-workflow.json`, suggest running `/mage:onboard` before feature work.
- In those repositories, workflow phases (spec, implement, test, review, PR, docs) run only when the developer types the `/mage:` command.
  Do not do phase work from a normal prompt; tell the developer which command to type.
- Never claim tests or checks passed unless you executed them in this session and read the output.
