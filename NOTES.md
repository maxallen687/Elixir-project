# Architecture Notes

## Data Model

**Separate `task_attempts` table** instead of embedded JSON on the tasks row. Main reason: avoids write amplification. At high throughput with up to 3 attempts each, that's a lot of UPDATE traffic on rows that might already be locked by status transitions. Bonus: we can query attempts independently (e.g. "all failed attempts in the last hour") and index them properly.

Trade-off is an extra JOIN on the detail endpoint, but that's a low-frequency read.

**PostgreSQL enum types** for status/type/priority — enforced at DB level, stored as integers internally (efficient), and changes require migrations (fine for a stable domain like task types).

**UUIDs** — safe for cursor pagination (no leaking of sequence info), distributed-friendly. 16 bytes vs 4-8 for integers, but not a concern here.

## Concurrency & Status Transitions

The state machine is guarded at multiple levels:

1. `Task.status_changeset/2` — application-level whitelist of valid transitions.
2. `UPDATE ... WHERE status = :expected` — optimistic locking via `update_all`. If someone else already transitioned the row, we get 0 rows back and return `{:error, :conflict}`.
3. Oban unique constraints on `task_id` across `[:available, :scheduled, :executing]` — prevents the same task from being picked up twice.

This covers the main races: two workers grabbing the same task, re-enqueue during processing, etc.

## Oban Setup

Two queues:
- `critical` (concurrency 10) — only for critical-priority tasks
- `default` (concurrency 5) — everything else

This way critical work isn't starved when the default queue is saturated. A single queue would need Oban Pro's SmartEngine for priority support.

Plugins:
- **Pruner** (7-day retention) — keeps `oban_jobs` from growing forever
- **Lifeline** (30min rescue) — recovers jobs stuck in "executing" after a crash. Without this, a node dying mid-process would leave jobs permanently stuck.
- **Reindexer** (weekly) — maintains index health as jobs accumulate

Task creation + Oban job insertion are wrapped in `Ecto.Multi` so they're atomic. No orphaned records if something crashes between the two inserts.

## OTP Architecture

**MetricsServer** — GenServer tracking throughput, avg processing time (EMA with α=0.1 for O(1) memory), and failure rate. Sliding window of timestamps for throughput (last 60s). At 10k/min peak that's ~10k timestamps in memory (~80KB), fine.

**SummaryCache** — ETS table for the `GROUP BY status` aggregation. 5s TTL + PubSub-driven invalidation. The ETS table is `:public` with `:read_concurrency`, so reads bypass the GenServer entirely. GenServer just owns the table and handles invalidation via PubSub subscription.

**PipelineSupervisor** — groups MetricsServer and SummaryCache under `:one_for_one`. Keeps their failures isolated from Oban/Repo/Endpoint.

**Application supervisor** uses `:rest_for_one` because there are real dependencies: if Repo dies, Oban and the pipeline need to restart. If only Endpoint dies, upstream stays running.

## PubSub Events

Every status transition broadcasts `{:status_changed, task}` on two topics:
- `"tasks"` — for aggregate consumers (cache invalidation)
- `"task:<id>"` — for per-task subscriptions (ready for WebSocket/LiveView later)

The broadcast infra is already there, so adding real-time updates would just be a channel that subscribes to the right topic.

## Database Indexes

1. `tasks_status_idx` — most common filter
2. `tasks_type_idx`, `tasks_priority_idx` — for type/priority filtering
3. `tasks_priority_inserted_at_idx` — CASE expression mapping priority to sort weight + `inserted_at DESC`. Covers default listing sort without runtime sorting.
4. `tasks_active_status_idx` — partial index on queued/processing only. Hot path for workers, stays small as completed tasks accumulate.
5. `task_attempts(task_id)`, unique on `(task_id, attempt_number)` — for the detail endpoint JOIN and uniqueness enforcement.

## Scaling Thoughts

At 10k tasks/min (~167 TPS):

- **DB writes**: 2 INSERTs per task (task + oban_job) in a transaction. PostgreSQL handles ~330 TPS fine with connection pooling.
- **Oban throughput**: 15 workers × average 1-8s sleep = roughly 2-15 tasks/sec/worker. At peak we'd need to bump concurrency or add nodes.
- **Summary aggregation**: `COUNT(*) GROUP BY` over millions of rows gets expensive. ETS cache reduces it to ~12 queries/min regardless of request volume.
- **Read replica**: list/summary endpoints are read-heavy and already eventually-consistent (cached summary has 5s lag anyway). Good candidate for a replica.
- **`oban_jobs` contention**: at very high throughput, advisory locks and polling become the bottleneck. Options: shard queues, Oban Pro SmartEngine, or separate Oban database.

## Testing Strategy

What's covered:
- Schema/changeset validation (valid, invalid, edge cases, all enum values)
- State machine transitions (valid + invalid)
- Context functions (CRUD, filtering, pagination, summary)
- Controller endpoints (success + error paths)
- Cursor-based pagination (no overlap between pages)
- MetricsServer (EMA, failure rate, throughput, reset)
- Oban worker (enqueuing, discard on missing/invalid tasks)

What I'd add with more time:
- Concurrent transition races (`Task.async` to verify exactly one wins)
- ETS cache TTL/invalidation behavior
- End-to-end: create via API → worker executes → verify final state
- Property-based tests with StreamData for changeset fuzzing
- Load testing with Benchee

## What I'd Build Next

- WebSocket channel for live status updates (PubSub infra already exists)
- Rate limiting (token bucket or PlugAttack)
- Telemetry events on every transition, wired to LiveDashboard
- Health check endpoint (`/health`) verifying Repo + Oban + MetricsServer
- Dead letter queue for permanently failed tasks
- Structured logging with task_id/type/priority metadata
