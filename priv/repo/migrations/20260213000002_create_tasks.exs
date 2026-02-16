defmodule TaskPipeline.Repo.Migrations.CreateTasks do
  use Ecto.Migration

  def change do
    execute(
      "CREATE TYPE task_type AS ENUM ('import', 'export', 'report', 'cleanup')",
      "DROP TYPE task_type"
    )

    execute(
      "CREATE TYPE task_priority AS ENUM ('low', 'normal', 'high', 'critical')",
      "DROP TYPE task_priority"
    )

    execute(
      "CREATE TYPE task_status AS ENUM ('queued', 'processing', 'completed', 'failed')",
      "DROP TYPE task_status"
    )

    create table(:tasks, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :title, :string, null: false
      add :type, :task_type, null: false
      add :priority, :task_priority, null: false, default: "normal"
      add :payload, :map, null: false
      add :max_attempts, :integer, null: false, default: 3
      add :status, :task_status, null: false, default: "queued"

      timestamps(type: :utc_datetime_usec)
    end

    create index(:tasks, [:status])
    create index(:tasks, [:type])
    create index(:tasks, [:priority])

    # Composite index matching our default sort order (priority weight ASC, inserted_at DESC).
    # Can't express CASE-based ordering with Ecto's create index, so raw SQL it is.
    execute(
      """
      CREATE INDEX tasks_priority_inserted_at_idx
      ON tasks (
        (CASE priority
          WHEN 'critical' THEN 0
          WHEN 'high' THEN 1
          WHEN 'normal' THEN 2
          WHEN 'low' THEN 3
        END),
        inserted_at DESC
      )
      """,
      "DROP INDEX tasks_priority_inserted_at_idx"
    )

    # Partial index — workers only care about queued/processing rows
    execute(
      """
      CREATE INDEX tasks_active_status_idx
      ON tasks (status, inserted_at DESC)
      WHERE status IN ('queued', 'processing')
      """,
      "DROP INDEX tasks_active_status_idx"
    )
  end
end
