defmodule TaskPipeline.Tasks.Task do
  @moduledoc """
  Ecto schema for a task work item.

  Lifecycle: queued → processing → completed
                         ↓
                    queued (retry)
                         ↓
                       failed
  """

  use Ecto.Schema
  import Ecto.Changeset

  alias TaskPipeline.Tasks.TaskAttempt

  @task_types ~w(import export report cleanup)a
  @task_priorities ~w(low normal high critical)a
  @task_statuses ~w(queued processing completed failed)a

  @valid_transitions %{
    queued: [:processing],
    processing: [:completed, :queued, :failed]
  }

  # Sleep duration ranges in ms, keyed by priority
  @sleep_ranges %{
    critical: {1_000, 2_000},
    high: {2_000, 4_000},
    normal: {4_000, 6_000},
    low: {6_000, 8_000}
  }

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "tasks" do
    field :title, :string
    field :type, Ecto.Enum, values: @task_types
    field :priority, Ecto.Enum, values: @task_priorities, default: :normal
    field :payload, :map
    field :max_attempts, :integer, default: 3
    field :status, Ecto.Enum, values: @task_statuses, default: :queued

    has_many :attempts, TaskAttempt

    timestamps(type: :utc_datetime_usec)
  end

  def create_changeset(task \\ %__MODULE__{}, attrs) do
    task
    |> cast(attrs, [:title, :type, :priority, :payload, :max_attempts])
    |> validate_required([:title, :type, :payload])
    |> validate_inclusion(:type, @task_types)
    |> validate_inclusion(:priority, @task_priorities)
    |> validate_length(:title, min: 1, max: 255)
    |> validate_number(:max_attempts, greater_than: 0, less_than_or_equal_to: 10)
    |> validate_payload()
    |> put_defaults()
  end

  def status_changeset(%__MODULE__{} = task, new_status) do
    changeset = change(task, status: new_status)

    if valid_transition?(task.status, new_status) do
      changeset
    else
      add_error(
        changeset,
        :status,
        "invalid transition from %{from} to %{to}",
        from: task.status,
        to: new_status
      )
    end
  end

  def sleep_range(priority), do: Map.fetch!(@sleep_ranges, priority)

  def sleep_duration(priority) do
    {min_ms, max_ms} = sleep_range(priority)
    min_ms + :rand.uniform(max_ms - min_ms + 1) - 1
  end

  def valid_transition?(from, to) do
    to in Map.get(@valid_transitions, from, [])
  end

  def priority_weight(:critical), do: 0
  def priority_weight(:high), do: 1
  def priority_weight(:normal), do: 2
  def priority_weight(:low), do: 3

  def task_types, do: @task_types
  def task_priorities, do: @task_priorities
  def task_statuses, do: @task_statuses

  defp validate_payload(changeset) do
    case get_field(changeset, :payload) do
      nil -> changeset
      payload when is_map(payload) -> changeset
      _ -> add_error(changeset, :payload, "must be a JSON object")
    end
  end

  defp put_defaults(changeset) do
    changeset
    |> put_default(:priority, :normal)
    |> put_default(:max_attempts, 3)
    |> put_change(:status, :queued)
  end

  defp put_default(changeset, field, default) do
    if get_field(changeset, field) do
      changeset
    else
      put_change(changeset, field, default)
    end
  end
end
