defmodule TaskPipelineWeb.TaskController do
  use TaskPipelineWeb, :controller

  alias TaskPipeline.Tasks
  alias TaskPipeline.Cache.SummaryCache
  alias TaskPipeline.Metrics.MetricsServer

  action_fallback TaskPipelineWeb.FallbackController

  # POST /api/tasks
  def create(conn, %{"task" => task_params}) do
    with {:ok, task} <- Tasks.create_task(task_params) do
      conn
      |> put_status(:created)
      |> put_resp_header("location", ~p"/api/tasks/#{task.id}")
      |> render(:create, task: task)
    end
  end

  def create(conn, _params) do
    conn
    |> put_status(:bad_request)
    |> json(%{error: %{status: 400, message: "Missing 'task' key in request body"}})
  end

  # GET /api/tasks
  def index(conn, params) do
    opts =
      []
      |> maybe_put(:status, params["status"])
      |> maybe_put(:type, params["type"])
      |> maybe_put(:priority, params["priority"])
      |> maybe_put(:cursor, params["cursor"])
      |> maybe_put_int(:limit, params["limit"])

    {tasks, meta} = Tasks.list_tasks(opts)
    render(conn, :index, tasks: tasks, meta: meta)
  end

  # GET /api/tasks/summary
  def summary(conn, _params) do
    summary = SummaryCache.get_summary()
    render(conn, :summary, summary: summary)
  end

  # GET /api/tasks/metrics
  def metrics(conn, _params) do
    metrics = MetricsServer.get_metrics()
    render(conn, :metrics, metrics: metrics)
  end

  # GET /api/tasks/:id
  def show(conn, %{"id" => id}) do
    with {:ok, task} <- Tasks.get_task(id) do
      render(conn, :show, task: task)
    end
  end

  # Helpers

  defp maybe_put(opts, _key, nil), do: opts
  defp maybe_put(opts, _key, ""), do: opts
  defp maybe_put(opts, key, value), do: Keyword.put(opts, key, value)

  defp maybe_put_int(opts, _key, nil), do: opts
  defp maybe_put_int(opts, _key, ""), do: opts

  defp maybe_put_int(opts, key, value) when is_binary(value) do
    case Integer.parse(value) do
      {int, ""} -> Keyword.put(opts, key, int)
      _ -> opts
    end
  end

  defp maybe_put_int(opts, key, value) when is_integer(value) do
    Keyword.put(opts, key, value)
  end
end
