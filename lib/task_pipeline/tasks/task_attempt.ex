defmodule TaskPipeline.Tasks.TaskAttempt do
  @moduledoc """
  Tracks individual processing attempts for a task.

  Separate table (vs embedded JSON array) to avoid write amplification
  on the tasks table and to allow independent querying/indexing.
  """

  use Ecto.Schema
  import Ecto.Changeset

  alias TaskPipeline.Tasks.Task

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "task_attempts" do
    field :attempt_number, :integer
    field :status, :string
    field :started_at, :utc_datetime_usec
    field :completed_at, :utc_datetime_usec
    field :duration_ms, :integer
    field :error_message, :string

    belongs_to :task, Task

    timestamps(type: :utc_datetime_usec)
  end

  def start_changeset(attrs) do
    %__MODULE__{}
    |> cast(attrs, [:task_id, :attempt_number, :started_at])
    |> validate_required([:task_id, :attempt_number, :started_at])
    |> validate_number(:attempt_number, greater_than: 0)
    |> put_change(:status, "running")
    |> unique_constraint([:task_id, :attempt_number])
    |> foreign_key_constraint(:task_id)
  end

  def complete_changeset(%__MODULE__{} = attempt, completed_at) do
    duration_ms = DateTime.diff(completed_at, attempt.started_at, :millisecond)

    change(attempt, %{
      status: "succeeded",
      completed_at: completed_at,
      duration_ms: duration_ms
    })
  end

  def fail_changeset(%__MODULE__{} = attempt, completed_at, error_message) do
    duration_ms = DateTime.diff(completed_at, attempt.started_at, :millisecond)

    change(attempt, %{
      status: "failed",
      completed_at: completed_at,
      duration_ms: duration_ms,
      error_message: error_message
    })
  end
end
