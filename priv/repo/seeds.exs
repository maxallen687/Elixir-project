# Populates the database with sample tasks across all statuses.
# Run with: mix run priv/repo/seeds.exs

alias TaskPipeline.Repo
alias TaskPipeline.Tasks.{Task, TaskAttempt}

Repo.delete_all(TaskAttempt)
Repo.delete_all(Task)

now = DateTime.utc_now() |> DateTime.truncate(:microsecond)

insert_task = fn attrs ->
  %Task{}
  |> Ecto.Changeset.change(attrs)
  |> Repo.insert!()
end

insert_attempt = fn task, attempt_num, status, error_msg ->
  started_at = DateTime.add(now, -:rand.uniform(300), :second)
  completed_at = DateTime.add(started_at, :rand.uniform(8), :second)
  duration_ms = DateTime.diff(completed_at, started_at, :millisecond)

  %TaskAttempt{}
  |> Ecto.Changeset.change(%{
    task_id: task.id,
    attempt_number: attempt_num,
    status: status,
    started_at: started_at,
    completed_at: completed_at,
    duration_ms: duration_ms,
    error_message: error_msg
  })
  |> Repo.insert!()
end

# --- Queued tasks ---

queued = [
  %{
    title: "Import customer data from CSV",
    type: :import,
    priority: :critical,
    payload: %{"source" => "s3", "bucket" => "data-imports", "key" => "customers.csv"},
    max_attempts: 3,
    status: :queued,
    inserted_at: DateTime.add(now, -60, :second),
    updated_at: DateTime.add(now, -60, :second)
  },
  %{
    title: "Export monthly financial report",
    type: :export,
    priority: :high,
    payload: %{"format" => "pdf", "period" => "2026-01"},
    max_attempts: 3,
    status: :queued,
    inserted_at: DateTime.add(now, -45, :second),
    updated_at: DateTime.add(now, -45, :second)
  },
  %{
    title: "Generate analytics dashboard report",
    type: :report,
    priority: :normal,
    payload: %{"dashboard_id" => "analytics-v2", "date_range" => "last_30_days"},
    max_attempts: 5,
    status: :queued,
    inserted_at: DateTime.add(now, -30, :second),
    updated_at: DateTime.add(now, -30, :second)
  },
  %{
    title: "Cleanup expired session tokens",
    type: :cleanup,
    priority: :low,
    payload: %{"older_than_days" => 30, "table" => "sessions"},
    max_attempts: 2,
    status: :queued,
    inserted_at: DateTime.add(now, -15, :second),
    updated_at: DateTime.add(now, -15, :second)
  },
  %{
    title: "Import product catalog from API",
    type: :import,
    priority: :normal,
    payload: %{"api_url" => "https://api.vendor.com/products", "batch_size" => 500},
    max_attempts: 3,
    status: :queued,
    inserted_at: DateTime.add(now, -10, :second),
    updated_at: DateTime.add(now, -10, :second)
  }
]

for attrs <- queued, do: insert_task.(attrs)

# --- Processing tasks ---

processing = [
  %{
    title: "Export user activity logs",
    type: :export,
    priority: :critical,
    payload: %{"user_ids" => [1, 2, 3], "format" => "json"},
    max_attempts: 3,
    status: :processing,
    inserted_at: DateTime.add(now, -120, :second),
    updated_at: DateTime.add(now, -5, :second)
  },
  %{
    title: "Generate compliance report",
    type: :report,
    priority: :high,
    payload: %{"report_type" => "gdpr", "region" => "EU"},
    max_attempts: 3,
    status: :processing,
    inserted_at: DateTime.add(now, -90, :second),
    updated_at: DateTime.add(now, -3, :second)
  }
]

for attrs <- processing do
  task = insert_task.(attrs)
  insert_attempt.(task, 1, "running", nil)
end

# --- Completed tasks ---

completed = [
  %{
    title: "Import historical transactions",
    type: :import,
    priority: :high,
    payload: %{"source" => "legacy_db", "table" => "transactions", "year" => 2025},
    max_attempts: 3,
    status: :completed,
    inserted_at: DateTime.add(now, -3600, :second),
    updated_at: DateTime.add(now, -3550, :second)
  },
  %{
    title: "Export quarterly earnings",
    type: :export,
    priority: :critical,
    payload: %{"quarter" => "Q4-2025", "format" => "xlsx"},
    max_attempts: 3,
    status: :completed,
    inserted_at: DateTime.add(now, -7200, :second),
    updated_at: DateTime.add(now, -7150, :second)
  },
  %{
    title: "Cleanup old audit logs",
    type: :cleanup,
    priority: :low,
    payload: %{"retention_days" => 90, "table" => "audit_logs"},
    max_attempts: 2,
    status: :completed,
    inserted_at: DateTime.add(now, -1800, :second),
    updated_at: DateTime.add(now, -1790, :second)
  },
  %{
    title: "Generate weekly summary report",
    type: :report,
    priority: :normal,
    payload: %{"week" => "2026-W06", "recipients" => ["team@example.com"]},
    max_attempts: 3,
    status: :completed,
    inserted_at: DateTime.add(now, -5400, :second),
    updated_at: DateTime.add(now, -5380, :second)
  },
  %{
    title: "Import vendor price list",
    type: :import,
    priority: :normal,
    payload: %{"vendor" => "acme", "file" => "prices_2026.csv"},
    max_attempts: 3,
    status: :completed,
    inserted_at: DateTime.add(now, -4200, :second),
    updated_at: DateTime.add(now, -4180, :second)
  },
  %{
    title: "Export customer segments",
    type: :export,
    priority: :high,
    payload: %{"segments" => ["premium", "enterprise"], "format" => "csv"},
    max_attempts: 3,
    status: :completed,
    inserted_at: DateTime.add(now, -2400, :second),
    updated_at: DateTime.add(now, -2380, :second)
  },
  %{
    title: "Cleanup temp upload files",
    type: :cleanup,
    priority: :low,
    payload: %{"directory" => "/tmp/uploads", "older_than_hours" => 24},
    max_attempts: 2,
    status: :completed,
    inserted_at: DateTime.add(now, -600, :second),
    updated_at: DateTime.add(now, -590, :second)
  },
  %{
    title: "Generate inventory report",
    type: :report,
    priority: :normal,
    payload: %{"warehouse" => "west-1", "include_zero_stock" => false},
    max_attempts: 3,
    status: :completed,
    inserted_at: DateTime.add(now, -900, :second),
    updated_at: DateTime.add(now, -885, :second)
  },
  %{
    title: "Import email contacts",
    type: :import,
    priority: :high,
    payload: %{"source" => "mailchimp", "list_id" => "abc123"},
    max_attempts: 3,
    status: :completed,
    inserted_at: DateTime.add(now, -1200, :second),
    updated_at: DateTime.add(now, -1185, :second)
  },
  %{
    title: "Export tax documents",
    type: :export,
    priority: :critical,
    payload: %{"year" => 2025, "entity" => "corp", "format" => "pdf"},
    max_attempts: 5,
    status: :completed,
    inserted_at: DateTime.add(now, -10_800, :second),
    updated_at: DateTime.add(now, -10_780, :second)
  },
  %{
    title: "Cleanup orphaned attachments",
    type: :cleanup,
    priority: :normal,
    payload: %{"storage" => "s3", "prefix" => "attachments/orphaned/"},
    max_attempts: 3,
    status: :completed,
    inserted_at: DateTime.add(now, -1500, :second),
    updated_at: DateTime.add(now, -1488, :second)
  },
  %{
    title: "Generate API usage report",
    type: :report,
    priority: :high,
    payload: %{"period" => "2026-01", "group_by" => "endpoint"},
    max_attempts: 3,
    status: :completed,
    inserted_at: DateTime.add(now, -2700, :second),
    updated_at: DateTime.add(now, -2685, :second)
  }
]

for attrs <- completed do
  task = insert_task.(attrs)
  insert_attempt.(task, 1, "succeeded", nil)
end

# --- Failed task (all retries exhausted) ---

failed_task =
  insert_task.(%{
    title: "Import corrupted data file",
    type: :import,
    priority: :high,
    payload: %{"source" => "ftp", "file" => "corrupted_data.csv"},
    max_attempts: 3,
    status: :failed,
    inserted_at: DateTime.add(now, -1800, :second),
    updated_at: DateTime.add(now, -1750, :second)
  })

for i <- 1..3 do
  insert_attempt.(failed_task, i, "failed", "Simulated failure (attempt #{i}/3)")
end

IO.puts("""
Seeded #{length(queued) + length(processing) + length(completed) + 1} tasks:
  #{length(queued)} queued, #{length(processing)} processing, \
#{length(completed)} completed, 1 failed
""")
