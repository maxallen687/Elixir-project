defmodule TaskPipeline.Repo.Migrations.CreateTaskAttempts do
  use Ecto.Migration

  def change do
    create table(:task_attempts, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :task_id, references(:tasks, type: :binary_id, on_delete: :delete_all), null: false

      add :attempt_number, :integer, null: false
      add :status, :string, null: false
      add :started_at, :utc_datetime_usec, null: false
      add :completed_at, :utc_datetime_usec
      add :duration_ms, :integer
      add :error_message, :text

      timestamps(type: :utc_datetime_usec)
    end

    create index(:task_attempts, [:task_id])
    create unique_index(:task_attempts, [:task_id, :attempt_number])
  end
end
