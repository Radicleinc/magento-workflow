# Cron, message queues, consumers, async operations

## Cron
- `etc/crontab.xml`: `<group id="default">` (or a custom group in `etc/cron_groups.xml` for long jobs) → `<job name="vendor_module_job" instance="..." method="execute"><schedule>*/15 * * * *</schedule>`.
- Configurable schedule: `<config_path>vendor/module/cron_expr</config_path>` instead of hardcoded.
- Jobs must be **idempotent and resumable**; process in batches; record progress; guard against overlap (lock via `LockManagerInterface`).
- Never assume cron runs exactly on time; never assume it runs at all locally — document manual run (`bin/magento cron:run --group=...`).
- Long-running jobs (> 1–2 min) belong in a separate group or a queue consumer.
- Log start/end/count at info level; errors with context, no PII.

## Message queues
Files: `etc/communication.xml` (topic + schema/handler), `etc/queue_topology.xml` (exchange → queue bindings),
`etc/queue_publisher.xml` (topic → exchange/connection), `etc/queue_consumer.xml` (consumer → queue + handler).
- Connection: `amqp` (RabbitMQ) when available, `db` fallback (MySQL queue) — the project config states which.
- Topic names: `vendor.module.entity.action`; message schema = a data interface or scalar types (serializable).
- Publish via `PublisherInterface::publish($topic, $message)` — only IDs/small payloads, not whole entities.
- Consumers: idempotent (messages can be redelivered), handle poison messages (log + reject, don't loop forever), respect `max_messages`.
- Deployment: consumers run via `cron_consumers_runner` (`consumers_wait_for_messages`, `multiple_processes` in env.php) or supervisor — new consumers must be added to deployment docs and, on Cloud, to `CRON_CONSUMERS_RUNNER` in `.magento.env.yaml`.
- Bulk/async APIs: `Magento\AsynchronousOperations` (bulk operations with status tracking) for admin mass actions and async REST (`/async/V1/...`).

## When to go async
| Situation | Pattern |
|---|---|
| Third-party sync on order placement | observer publishes order ID → consumer calls ERP |
| Admin mass action over thousands of entities | bulk operation + consumer |
| Nightly recalculation | cron in its own group, batched |
| Webhook from external system | controller validates signature, publishes, returns 200 fast |
