# This file is responsible for configuring your application
# and its dependencies with the aid of the Config module.
#
# This configuration file is loaded before any dependency and
# is restricted to this project.

import Config

config :task_pipeline,
  ecto_repos: [TaskPipeline.Repo],
  generators: [timestamp_type: :utc_datetime]

config :task_pipeline, TaskPipelineWeb.Endpoint,
  url: [host: "localhost"],
  adapter: Bandit.PhoenixAdapter,
  render_errors: [
    formats: [json: TaskPipelineWeb.ErrorJSON],
    layout: false
  ],
  pubsub_server: TaskPipeline.PubSub,
  live_view: [signing_salt: "4HGIVQNM"]

# Oban — two queues: :critical gets dedicated concurrency so critical-priority
# tasks don't get stuck behind a backlog of lower-priority work.
config :task_pipeline, Oban,
  engine: Oban.Engines.Basic,
  repo: TaskPipeline.Repo,
  queues: [critical: 10, default: 5],
  plugins: [
    {Oban.Plugins.Pruner, max_age: 7 * 24 * 60 * 60},
    {Oban.Plugins.Lifeline, rescue_after: :timer.minutes(30)},
    {Oban.Plugins.Reindexer, schedule: "@weekly"}
  ]

config :logger, :default_formatter,
  format: "$time $metadata[$level] $message\n",
  metadata: [:request_id]

config :phoenix, :json_library, Jason

# Import environment specific config. This must remain at the bottom
# of this file so it overrides the configuration defined above.
import_config "#{config_env()}.exs"
