defmodule TaskPipeline.Cache.SummaryCache do
  @moduledoc """
  ETS-backed cache for the task summary endpoint.

  Keeps aggregated counts with a short TTL (5s) and invalidates on PubSub
  task events. The ETS table is `:public` with `:read_concurrency` so
  lookups bypass the GenServer entirely — the GenServer just owns the table
  and handles invalidation.
  """

  use GenServer

  alias TaskPipeline.Tasks

  @table __MODULE__
  @cache_key :summary
  @ttl_ms 5_000

  def start_link(opts \\ []) do
    name = Keyword.get(opts, :name, __MODULE__)
    GenServer.start_link(__MODULE__, opts, name: name)
  end

  @doc "Returns cached summary or fetches from DB on miss."
  def get_summary do
    case lookup() do
      {:ok, summary} -> summary
      :miss -> fetch_and_cache()
    end
  end

  def invalidate do
    :ets.delete(@table, @cache_key)
    :ok
  rescue
    ArgumentError -> :ok
  end

  # Callbacks

  @impl true
  def init(_opts) do
    :ets.new(@table, [:set, :public, :named_table, read_concurrency: true])
    Phoenix.PubSub.subscribe(TaskPipeline.PubSub, "tasks")
    {:ok, %{}}
  end

  @impl true
  def handle_info({event, _task}, state) when event in [:created, :status_changed] do
    invalidate()
    {:noreply, state}
  end

  def handle_info(_msg, state), do: {:noreply, state}

  # Internal

  defp fetch_and_cache do
    summary = Tasks.summary()
    put_cache(summary)
    summary
  end

  defp put_cache(summary) do
    expires_at = System.monotonic_time(:millisecond) + @ttl_ms
    :ets.insert(@table, {@cache_key, summary, expires_at})
  rescue
    ArgumentError -> :ok
  end

  defp lookup do
    case :ets.lookup(@table, @cache_key) do
      [{@cache_key, summary, expires_at}] ->
        if System.monotonic_time(:millisecond) < expires_at, do: {:ok, summary}, else: :miss

      [] ->
        :miss
    end
  rescue
    ArgumentError -> :miss
  end
end
