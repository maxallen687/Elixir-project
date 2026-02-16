defmodule TaskPipeline.Metrics.MetricsServer do
  @moduledoc """
  GenServer tracking real-time processing metrics: completion/failure counts,
  average processing time (exponential moving average, α=0.1), throughput
  per minute via sliding window, and failure rate.

  Ephemeral by design — state resets on restart. Acceptable since these
  are statistical, not transactional.
  """

  use GenServer

  @ema_alpha 0.1
  @window_seconds 60

  def start_link(opts \\ []) do
    name = Keyword.get(opts, :name, __MODULE__)
    GenServer.start_link(__MODULE__, opts, name: name)
  end

  def record_completion(processing_time_ms, server \\ __MODULE__) do
    GenServer.cast(server, {:completion, processing_time_ms})
  end

  def record_failure(processing_time_ms, server \\ __MODULE__) do
    GenServer.cast(server, {:failure, processing_time_ms})
  end

  def get_metrics(server \\ __MODULE__) do
    GenServer.call(server, :get_metrics)
  end

  def reset(server \\ __MODULE__) do
    GenServer.call(server, :reset)
  end

  # Callbacks

  @impl true
  def init(_opts), do: {:ok, fresh_state()}

  @impl true
  def handle_cast({:completion, ms}, state) do
    now = System.monotonic_time(:second)

    state =
      state
      |> update_avg(ms)
      |> Map.update!(:total_completed, &(&1 + 1))
      |> Map.update!(:total_processed, &(&1 + 1))
      |> push_event(now)

    {:noreply, state}
  end

  def handle_cast({:failure, ms}, state) do
    now = System.monotonic_time(:second)

    state =
      state
      |> update_avg(ms)
      |> Map.update!(:total_failed, &(&1 + 1))
      |> Map.update!(:total_processed, &(&1 + 1))
      |> push_event(now)

    {:noreply, state}
  end

  @impl true
  def handle_call(:get_metrics, _from, state) do
    now = System.monotonic_time(:second)
    state = prune_window(state, now)

    metrics = %{
      total_completed: state.total_completed,
      total_failed: state.total_failed,
      total_processed: state.total_processed,
      avg_processing_time_ms: round_or_nil(state.avg_processing_time_ms),
      throughput_per_minute: length(state.window),
      failure_rate: failure_rate(state)
    }

    {:reply, metrics, state}
  end

  def handle_call(:reset, _from, _state) do
    {:reply, :ok, fresh_state()}
  end

  # Internals

  defp fresh_state do
    %{
      total_completed: 0,
      total_failed: 0,
      total_processed: 0,
      avg_processing_time_ms: nil,
      window: []
    }
  end

  defp update_avg(%{avg_processing_time_ms: nil} = state, ms) do
    %{state | avg_processing_time_ms: ms * 1.0}
  end

  defp update_avg(%{avg_processing_time_ms: avg} = state, ms) do
    %{state | avg_processing_time_ms: @ema_alpha * ms + (1 - @ema_alpha) * avg}
  end

  defp push_event(state, now) do
    state
    |> Map.update!(:window, &[now | &1])
    |> prune_window(now)
  end

  defp prune_window(state, now) do
    cutoff = now - @window_seconds
    Map.update!(state, :window, &Enum.filter(&1, fn t -> t >= cutoff end))
  end

  defp failure_rate(%{total_processed: 0}), do: 0.0

  defp failure_rate(%{total_failed: f, total_processed: t}) do
    Float.round(f / t * 100, 2)
  end

  defp round_or_nil(nil), do: nil
  defp round_or_nil(val), do: round(val)
end
