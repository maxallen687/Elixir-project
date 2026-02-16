defmodule TaskPipelineWeb.Router do
  use TaskPipelineWeb, :router

  pipeline :api do
    plug :accepts, ["json"]
  end

  scope "/api", TaskPipelineWeb do
    pipe_through :api

    get "/tasks/summary", TaskController, :summary
    get "/tasks/metrics", TaskController, :metrics
    resources "/tasks", TaskController, only: [:create, :index, :show]
  end

  if Application.compile_env(:task_pipeline, :dev_routes) do
    import Phoenix.LiveDashboard.Router

    scope "/dev" do
      pipe_through [:fetch_session, :protect_from_forgery]
      live_dashboard "/dashboard", metrics: TaskPipelineWeb.Telemetry
    end
  end
end
