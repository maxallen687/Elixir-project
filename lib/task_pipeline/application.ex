defmodule TaskPipeline.Application do
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    children = [
      TaskPipelineWeb.Telemetry,
      TaskPipeline.Repo,
      {DNSCluster, query: Application.get_env(:task_pipeline, :dns_cluster_query) || :ignore},
      {Phoenix.PubSub, name: TaskPipeline.PubSub},
      {Oban, Application.fetch_env!(:task_pipeline, Oban)},
      TaskPipeline.PipelineSupervisor,
      TaskPipelineWeb.Endpoint
    ]

    # :rest_for_one — if Repo crashes, everything downstream (Oban, pipeline,
    # endpoint) restarts. If only the endpoint crashes, upstream stays up.
    opts = [strategy: :rest_for_one, name: TaskPipeline.Supervisor]
    Supervisor.start_link(children, opts)
  end

  @impl true
  def config_change(changed, _new, removed) do
    TaskPipelineWeb.Endpoint.config_change(changed, removed)
    :ok
  end
end
