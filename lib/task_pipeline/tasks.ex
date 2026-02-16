defmodule TaskPipeline.Tasks do
  @moduledoc """
  Public API for task lifecycle management.

  Handles creation (transactional with Oban), querying with cursor-based
  pagination, and status transitions with optimistic locking.
  """

  import Ecto.Query, warn: false

  alias Ecto.Multi
  alias TaskPipeline.Repo
  alias TaskPipeline.Tasks.{Task, TaskAttempt}
  alias TaskPipeline.Workers.TaskWorker

  @pubsub TaskPipeline.PubSub
  @tasks_topic "tasks"

  ## Creation

  @doc """
  Creates a task and enqueues an Oban job atomically via Ecto.Multi.
  """
  def create_task(attrs) do
    changeset = Task.create_changeset(attrs)

    Multi.new()
    |> Multi.insert(:task, changeset)
    |> Multi.run(:oban_job, fn _repo, %{task: task} ->
      job_args = %{
        "task_id" => task.id,
        "priority" => to_string(task.priority),
        "type" => to_string(task.type)
      }

      queue = oban_queue_for_priority(task.priority)

      TaskWorker.new(job_args, queue: queue, max_attempts: task.max_attempts)
      |> Oban.insert()
    end)
    |> Repo.transaction()
    |> case do
      {:ok, %{task: task}} ->
        broadcast(:created, task)
        {:ok, task}

      {:error, :task, changeset, _} ->
        {:error, changeset}

      {:error, :oban_job, reason, _} ->
        {:error, reason}
    end
  end

  ## Querying

  @doc """
  Lists tasks with optional filtering and cursor-based pagination.

  Opts: `:status`, `:type`, `:priority`, `:cursor`, `:limit` (default 50, max 100).
  Sorted by priority (critical first), then newest first.

  Invalid filter values are silently ignored (returns unfiltered results).
  """
  def list_tasks(opts \\ []) do
    limit = opts |> Keyword.get(:limit, 50) |> min(100) |> max(1)

    query =
      Task
      |> apply_filters(opts)
      |> apply_cursor(opts[:cursor])
      |> order_by_priority_and_time()
      |> limit(^(limit + 1))

    tasks = Repo.all(query)

    # Fetch N+1 to determine if there's a next page
    {page_tasks, has_next} =
      if length(tasks) > limit do
        {Enum.take(tasks, limit), true}
      else
        {tasks, false}
      end

    next_cursor =
      if has_next do
        page_tasks |> List.last() |> Map.get(:id)
      end

    meta = %{
      count: length(page_tasks),
      has_next: has_next,
      next_cursor: next_cursor
    }

    {page_tasks, meta}
  end

  def get_task(id) do
    case Repo.get(Task, id) do
      nil ->
        {:error, :not_found}

      task ->
        task =
          Repo.preload(task,
            attempts: from(a in TaskAttempt, order_by: [asc: a.attempt_number])
          )

        {:ok, task}
    end
  end

  @doc """
  Aggregate counts by status. Used by the summary endpoint.
  """
  def summary do
    Task
    |> group_by([t], t.status)
    |> select([t], {t.status, count(t.id)})
    |> Repo.all()
    |> Map.new()
    |> then(&Map.merge(%{queued: 0, processing: 0, completed: 0, failed: 0}, &1))
  end

  ## Status transitions
  #
  # All transitions use UPDATE ... WHERE status = <expected> to guard
  # against concurrent modifications (optimistic locking pattern).

  def transition_to_processing(task_id) do
    do_transition(task_id, :queued, :processing)
  end

  def transition_to_completed(task_id) do
    do_transition(task_id, :processing, :completed)
  end

  def transition_to_failed_or_retry(task_id, current_attempt) do
    case Repo.get(Task, task_id) do
      nil ->
        {:error, :not_found}

      %Task{status: :processing, max_attempts: max} when current_attempt >= max ->
        do_transition(task_id, :processing, :failed)

      %Task{status: :processing} ->
        do_transition(task_id, :processing, :queued)

      _other ->
        {:error, :conflict}
    end
  end

  defp do_transition(task_id, from_status, to_status) do
    now = DateTime.utc_now()

    {count, _} =
      Task
      |> where([t], t.id == ^task_id and t.status == ^from_status)
      |> Repo.update_all(set: [status: to_status, updated_at: now])

    case count do
      1 ->
        task = Repo.get!(Task, task_id)
        broadcast(:status_changed, task)
        {:ok, task}

      0 ->
        if Repo.get(Task, task_id), do: {:error, :conflict}, else: {:error, :not_found}
    end
  end

  ## Attempt tracking

  def record_attempt_start(task_id, attempt_number) do
    %{task_id: task_id, attempt_number: attempt_number, started_at: DateTime.utc_now()}
    |> TaskAttempt.start_changeset()
    |> Repo.insert()
  end

  def record_attempt_success(%TaskAttempt{} = attempt) do
    attempt
    |> TaskAttempt.complete_changeset(DateTime.utc_now())
    |> Repo.update()
  end

  def record_attempt_failure(%TaskAttempt{} = attempt, error_message) do
    attempt
    |> TaskAttempt.fail_changeset(DateTime.utc_now(), error_message)
    |> Repo.update()
  end

  def count_attempts(task_id) do
    TaskAttempt
    |> where([a], a.task_id == ^task_id)
    |> Repo.aggregate(:count)
  end

  ## PubSub

  defp broadcast(event, task) do
    Phoenix.PubSub.broadcast(@pubsub, @tasks_topic, {event, task})
    Phoenix.PubSub.broadcast(@pubsub, "task:#{task.id}", {event, task})
  end

  def subscribe_to_tasks, do: Phoenix.PubSub.subscribe(@pubsub, @tasks_topic)
  def subscribe_to_task(task_id), do: Phoenix.PubSub.subscribe(@pubsub, "task:#{task_id}")

  ## Private — filtering

  defp apply_filters(query, opts) do
    query
    |> maybe_filter(:status, opts[:status], Task.task_statuses())
    |> maybe_filter(:type, opts[:type], Task.task_types())
    |> maybe_filter(:priority, opts[:priority], Task.task_priorities())
  end

  defp maybe_filter(query, _field, nil, _valid), do: query
  defp maybe_filter(query, _field, "", _valid), do: query

  defp maybe_filter(query, :status, val, valid) do
    case cast_filter(val, valid) do
      {:ok, atom} -> where(query, [t], t.status == ^atom)
      :error -> query
    end
  end

  defp maybe_filter(query, :type, val, valid) do
    case cast_filter(val, valid) do
      {:ok, atom} -> where(query, [t], t.type == ^atom)
      :error -> query
    end
  end

  defp maybe_filter(query, :priority, val, valid) do
    case cast_filter(val, valid) do
      {:ok, atom} -> where(query, [t], t.priority == ^atom)
      :error -> query
    end
  end

  defp cast_filter(val, valid) when is_atom(val) do
    if val in valid, do: {:ok, val}, else: :error
  end

  defp cast_filter(val, valid) when is_binary(val) do
    atom = String.to_existing_atom(val)
    if atom in valid, do: {:ok, atom}, else: :error
  rescue
    ArgumentError -> :error
  end

  ## Private — cursor pagination

  defp apply_cursor(query, nil), do: query

  defp apply_cursor(query, cursor_id) when is_binary(cursor_id) do
    # Mixed ASC/DESC sort means we can't use a simple tuple comparison.
    # We need an explicit OR chain: higher priority weight, OR same weight
    # with older timestamp, OR same weight+timestamp with smaller id.
    cursor_uuid = Ecto.UUID.dump!(cursor_id)

    where(
      query,
      [t],
      fragment(
        """
        (
          (CASE ?
            WHEN 'critical' THEN 0 WHEN 'high' THEN 1
            WHEN 'normal' THEN 2  WHEN 'low' THEN 3
          END) > (SELECT CASE priority
            WHEN 'critical' THEN 0 WHEN 'high' THEN 1
            WHEN 'normal' THEN 2  WHEN 'low' THEN 3
          END FROM tasks WHERE id = ?)
          OR (
            (CASE ?
              WHEN 'critical' THEN 0 WHEN 'high' THEN 1
              WHEN 'normal' THEN 2  WHEN 'low' THEN 3
            END) = (SELECT CASE priority
              WHEN 'critical' THEN 0 WHEN 'high' THEN 1
              WHEN 'normal' THEN 2  WHEN 'low' THEN 3
            END FROM tasks WHERE id = ?)
            AND ? < (SELECT inserted_at FROM tasks WHERE id = ?)
          )
          OR (
            (CASE ?
              WHEN 'critical' THEN 0 WHEN 'high' THEN 1
              WHEN 'normal' THEN 2  WHEN 'low' THEN 3
            END) = (SELECT CASE priority
              WHEN 'critical' THEN 0 WHEN 'high' THEN 1
              WHEN 'normal' THEN 2  WHEN 'low' THEN 3
            END FROM tasks WHERE id = ?)
            AND ? = (SELECT inserted_at FROM tasks WHERE id = ?)
            AND ? < (SELECT id FROM tasks WHERE id = ?)
          )
        )
        """,
        t.priority,
        ^cursor_uuid,
        t.priority,
        ^cursor_uuid,
        t.inserted_at,
        ^cursor_uuid,
        t.priority,
        ^cursor_uuid,
        t.inserted_at,
        ^cursor_uuid,
        t.id,
        ^cursor_uuid
      )
    )
  end

  defp order_by_priority_and_time(query) do
    order_by(
      query,
      [t],
      asc:
        fragment(
          "CASE ? WHEN 'critical' THEN 0 WHEN 'high' THEN 1 WHEN 'normal' THEN 2 WHEN 'low' THEN 3 END",
          t.priority
        ),
      desc: t.inserted_at,
      desc: t.id
    )
  end

  defp oban_queue_for_priority(:critical), do: :critical
  defp oban_queue_for_priority(_), do: :default
end
