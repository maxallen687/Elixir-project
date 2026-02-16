defmodule TaskPipeline.Workers.TaskWorker do
  @moduledoc """
  Oban worker that processes task work items.

  Flow: transition to :processing -> record attempt -> sleep (simulated work)
  -> 20% chance of failure -> update attempt + task status accordingly.
  """

  use Oban.Worker,
    queue: :default,
    max_attempts: 3,
    unique: [fields: [:args], keys: [:task_id], states: [:available, :scheduled, :executing]]

  require Logger

  alias TaskPipeline.Tasks
  alias TaskPipeline.Tasks.Task
  alias TaskPipeline.Metrics.MetricsServer

  @failure_rate Application.compile_env(:task_pipeline, :simulated_failure_rate, 0.20)

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"task_id" => task_id, "priority" => priority}, attempt: attempt}) do
    priority_atom = String.to_existing_atom(priority)
    Logger.metadata(task_id: task_id, attempt: attempt)

    Logger.info("Starting task processing, priority=#{priority}")

    with {:ok, task} <- Tasks.transition_to_processing(task_id),
         {:ok, attempt_record} <- Tasks.record_attempt_start(task_id, attempt) do
      process_task(task, attempt_record, priority_atom, attempt)
    else
      {:error, :conflict} ->
        Logger.warning("Task not in queued state, discarding")
        :discard

      {:error, :not_found} ->
        Logger.error("Task not found, discarding")
        :discard

      {:error, reason} ->
        Logger.error("Failed to start processing: #{inspect(reason)}")
        {:error, reason}
    end
  end

  defp process_task(task, attempt_record, priority_atom, attempt_number) do
    started_at = System.monotonic_time(:millisecond)
    sleep_ms = Task.sleep_duration(priority_atom)

    Logger.info("Sleeping #{sleep_ms}ms")
    Process.sleep(sleep_ms)

    processing_time = System.monotonic_time(:millisecond) - started_at

    if should_fail?() do
      handle_failure(task, attempt_record, attempt_number, processing_time)
    else
      handle_success(task, attempt_record, processing_time)
    end
  end

  defp handle_success(task, attempt_record, processing_time) do
    Tasks.record_attempt_success(attempt_record)
    Tasks.transition_to_completed(task.id)
    MetricsServer.record_completion(processing_time)

    Logger.info("Completed in #{processing_time}ms")
    :ok
  end

  defp handle_failure(task, attempt_record, attempt_number, processing_time) do
    error_message = "Simulated failure (attempt #{attempt_number}/#{task.max_attempts})"

    Tasks.record_attempt_failure(attempt_record, error_message)
    Tasks.transition_to_failed_or_retry(task.id, attempt_number)
    MetricsServer.record_failure(processing_time)

    Logger.warning("Failed: #{error_message}")

    # Tell Oban whether to retry or give up
    if attempt_number >= task.max_attempts do
      :discard
    else
      {:error, error_message}
    end
  end

  defp should_fail?, do: :rand.uniform() < @failure_rate
end
