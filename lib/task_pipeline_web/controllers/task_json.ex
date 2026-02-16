defmodule TaskPipelineWeb.TaskJSON do
  alias TaskPipeline.Tasks.{Task, TaskAttempt}

  def index(%{tasks: tasks, meta: meta}) do
    %{data: Enum.map(tasks, &task_summary/1), meta: meta}
  end

  def show(%{task: task}), do: %{data: task_detail(task)}
  def create(%{task: task}), do: %{data: task_summary(task)}
  def summary(%{summary: summary}), do: %{data: summary}
  def metrics(%{metrics: metrics}), do: %{data: metrics}

  defp task_summary(%Task{} = task) do
    %{
      id: task.id,
      title: task.title,
      type: task.type,
      priority: task.priority,
      status: task.status,
      max_attempts: task.max_attempts,
      inserted_at: task.inserted_at,
      updated_at: task.updated_at
    }
  end

  defp task_detail(%Task{} = task) do
    %{
      id: task.id,
      title: task.title,
      type: task.type,
      priority: task.priority,
      payload: task.payload,
      status: task.status,
      max_attempts: task.max_attempts,
      attempts: render_attempts(task),
      inserted_at: task.inserted_at,
      updated_at: task.updated_at
    }
  end

  defp render_attempts(%Task{attempts: %Ecto.Association.NotLoaded{}}), do: []

  defp render_attempts(%Task{attempts: attempts}) do
    Enum.map(attempts, fn %TaskAttempt{} = a ->
      %{
        id: a.id,
        attempt_number: a.attempt_number,
        status: a.status,
        started_at: a.started_at,
        completed_at: a.completed_at,
        duration_ms: a.duration_ms,
        error_message: a.error_message
      }
    end)
  end
end
