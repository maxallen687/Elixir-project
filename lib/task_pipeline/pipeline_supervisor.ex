defmodule TaskPipeline.PipelineSupervisor do
  @moduledoc """
  Supervises the pipeline's custom OTP processes (MetricsServer, SummaryCache).

  Kept separate from the app supervisor so a crash here doesn't take down
  Oban or the web endpoint. Uses :one_for_one since the children are independent.
  """

  use Supervisor

  def start_link(init_arg) do
    Supervisor.start_link(__MODULE__, init_arg, name: __MODULE__)
  end

  @impl true
  def init(_init_arg) do
    children = [
      TaskPipeline.Metrics.MetricsServer,
      TaskPipeline.Cache.SummaryCache
    ]

    Supervisor.init(children, strategy: :one_for_one)
  end
end
