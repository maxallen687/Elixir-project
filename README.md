# Task Pipeline

Backend API for async task processing. Tasks are created via the API, processed in the background by Oban workers, and tracked through their lifecycle.

Built with Elixir, Phoenix, Ecto, PostgreSQL, and Oban.

## Requirements

- Elixir >= 1.19.5
- Erlang/OTP >= 28.3
- PostgreSQL >= 14

A `.tool-versions` file is included for asdf/mise.

## Setup

```bash
mix setup        # deps.get + ecto.create + ecto.migrate + seeds
mix phx.server   # or: iex -S mix phx.server
```

Server runs at http://localhost:4000.

## API

### Create a task

```bash
curl -X POST http://localhost:4000/api/tasks \
  -H "Content-Type: application/json" \
  -d '{
    "task": {
      "title": "Import user data",
      "type": "import",
      "priority": "high",
      "payload": {"source": "csv", "url": "https://example.com/data.csv"},
      "max_attempts": 3
    }
  }'
```

### List tasks

```bash
curl http://localhost:4000/api/tasks
curl "http://localhost:4000/api/tasks?status=queued&type=import&priority=high"
curl "http://localhost:4000/api/tasks?limit=10&cursor=<task_id>"
```

### Get task details

```bash
curl http://localhost:4000/api/tasks/<task_id>
```

### Summary (counts by status)

```bash
curl http://localhost:4000/api/tasks/summary
```

### Metrics

```bash
curl http://localhost:4000/api/tasks/metrics
```

## Architecture

- **Oban** for background processing with retry logic, two queues (critical + default)
- **GenServer** for real-time metrics (EMA processing time, throughput, failure rate)
- **ETS** cache for summary endpoint (TTL + PubSub invalidation)
- **PubSub** event broadcasting on status changes
- Custom supervision tree with `:rest_for_one`

See [NOTES.md](NOTES.md) for detailed architecture decisions and scaling analysis.

## Tests

```bash
mix test
```

## LiveDashboard

Dev only: http://localhost:4000/dev/dashboard
