defmodule TaskPipeline.TaskFixtures do
  @moduledoc false

  alias TaskPipeline.Repo
  alias TaskPipeline.Tasks.{Task, TaskAttempt}

  def valid_task_attrs(overrides \\ %{}) do
    Map.merge(
      %{
        title: "Test task #{System.unique_integer([:positive])}",
        type: "import",
        priority: "normal",
        payload: %{"key" => "value"},
        max_attempts: 3
      },
      overrides
    )
  end

  def insert_task(overrides \\ %{}) do
    attrs =
      Map.merge(
        %{
          title: "Test task #{System.unique_integer([:positive])}",
          type: :import,
          priority: :normal,
          payload: %{"key" => "value"},
          max_attempts: 3,
          status: :queued
        },
        overrides
      )

    %Task{}
    |> Ecto.Changeset.change(attrs)
    |> Repo.insert!()
  end

  def insert_attempt(task, overrides \\ %{}) do
    attrs =
      Map.merge(
        %{
          task_id: task.id,
          attempt_number: 1,
          status: "running",
          started_at: DateTime.utc_now()
        },
        overrides
      )

    %TaskAttempt{}
    |> Ecto.Changeset.change(attrs)
    |> Repo.insert!()
  end
end
