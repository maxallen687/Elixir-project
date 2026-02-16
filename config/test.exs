import Config

# Configure your database
#
# The MIX_TEST_PARTITION environment variable can be used
# to provide built-in test partitioning in CI environment.
# Run `mix help test` for more information.
config :task_pipeline, TaskPipeline.Repo,
  username: "postgres",
  password: "postgres",
  hostname: "localhost",
  database: "task_pipeline_test#{System.get_env("MIX_TEST_PARTITION")}",
  pool: Ecto.Adapters.SQL.Sandbox,
  pool_size: System.schedulers_online() * 2

# We don't run a server during test. If one is required,
# you can enable the server option below.
config :task_pipeline, TaskPipelineWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4002],
  secret_key_base: "2v3cHjDQIkIZJDBJk1kAKj1ZNpAiXAnTvzcqBGxvU8oTPGCn2VZZh7XBgk+I9G2K",
  server: false

# Oban: use manual testing mode so jobs don't execute automatically
config :task_pipeline, Oban, testing: :manual

# Print only warnings and errors during test
config :logger, level: :warning

# Initialize plugs at runtime for faster test compilation
config :phoenix, :plug_init_mode, :runtime

# Sort query params output of verified routes for robust url comparisons
config :phoenix,
  sort_verified_routes_query_params: true
