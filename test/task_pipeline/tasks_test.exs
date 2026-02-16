defmodule TaskPipeline.TasksTest do
  use TaskPipeline.DataCase, async: true
  use Oban.Testing, repo: TaskPipeline.Repo

  alias TaskPipeline.Tasks
  alias TaskPipeline.Tasks.Task

  import TaskPipeline.TaskFixtures

  describe "create_task/1" do
    test "inserts task and enqueues Oban job" do
      attrs = valid_task_attrs()
      assert {:ok, %Task{} = task} = Tasks.create_task(attrs)

      assert task.title == attrs.title
      assert task.type == :import
      assert task.priority == :normal
      assert task.payload == attrs.payload
      assert task.max_attempts == 3
      assert task.status == :queued

      assert_enqueued(worker: TaskPipeline.Workers.TaskWorker, args: %{"task_id" => task.id})
    end

    test "critical tasks go to the critical queue" do
      attrs = valid_task_attrs(%{priority: "critical"})
      assert {:ok, task} = Tasks.create_task(attrs)
      assert task.priority == :critical

      assert_enqueued(
        worker: TaskPipeline.Workers.TaskWorker,
        queue: :critical,
        args: %{"task_id" => task.id}
      )
    end

    test "returns error changeset for invalid attrs" do
      assert {:error, changeset} = Tasks.create_task(%{})
      refute changeset.valid?
    end
  end

  describe "list_tasks/1" do
    test "sorted by priority (critical first) then newest first" do
      t_low = insert_task(%{priority: :low, inserted_at: ~U[2026-01-01 12:00:00.000000Z]})
      t_crit = insert_task(%{priority: :critical, inserted_at: ~U[2026-01-01 11:00:00.000000Z]})
      _t_norm = insert_task(%{priority: :normal, inserted_at: ~U[2026-01-01 13:00:00.000000Z]})

      {tasks, _meta} = Tasks.list_tasks()
      ids = Enum.map(tasks, & &1.id)

      assert List.first(ids) == t_crit.id
      assert List.last(ids) == t_low.id
    end

    test "filters by status" do
      insert_task(%{status: :queued})
      completed = insert_task(%{status: :completed})

      {tasks, _} = Tasks.list_tasks(status: :completed)
      assert length(tasks) == 1
      assert hd(tasks).id == completed.id
    end

    test "filters by type" do
      insert_task(%{type: :import})
      export = insert_task(%{type: :export})

      {tasks, _} = Tasks.list_tasks(type: :export)
      assert length(tasks) == 1
      assert hd(tasks).id == export.id
    end

    test "filters by priority" do
      insert_task(%{priority: :low})
      critical = insert_task(%{priority: :critical})

      {tasks, _} = Tasks.list_tasks(priority: :critical)
      assert length(tasks) == 1
      assert hd(tasks).id == critical.id
    end

    test "pagination with limit" do
      for _ <- 1..5, do: insert_task()

      {tasks, meta} = Tasks.list_tasks(limit: 2)
      assert length(tasks) == 2
      assert meta.has_next == true
      assert meta.next_cursor != nil
    end

    test "cursor-based pagination produces non-overlapping pages" do
      for i <- 1..5 do
        insert_task(%{
          priority: :normal,
          inserted_at: DateTime.add(~U[2026-01-01 00:00:00.000000Z], -i, :second)
        })
      end

      {page1, meta1} = Tasks.list_tasks(limit: 2)
      assert length(page1) == 2
      assert meta1.has_next

      {page2, _meta2} = Tasks.list_tasks(limit: 2, cursor: meta1.next_cursor)
      assert length(page2) == 2

      page1_ids = MapSet.new(Enum.map(page1, & &1.id))
      page2_ids = MapSet.new(Enum.map(page2, & &1.id))
      assert MapSet.disjoint?(page1_ids, page2_ids)
    end

    test "empty result" do
      {tasks, meta} = Tasks.list_tasks(status: :failed)
      assert tasks == []
      assert meta.count == 0
      assert meta.has_next == false
    end
  end

  describe "get_task/1" do
    test "returns task with preloaded attempts" do
      task = insert_task()
      insert_attempt(task, %{attempt_number: 1})

      assert {:ok, fetched} = Tasks.get_task(task.id)
      assert fetched.id == task.id
      assert length(fetched.attempts) == 1
      assert hd(fetched.attempts).attempt_number == 1
    end

    test "not found" do
      assert {:error, :not_found} = Tasks.get_task(Ecto.UUID.generate())
    end
  end

  describe "summary/0" do
    test "counts by status" do
      insert_task(%{status: :queued})
      insert_task(%{status: :queued})
      insert_task(%{status: :processing})
      insert_task(%{status: :completed})
      insert_task(%{status: :completed})
      insert_task(%{status: :completed})
      insert_task(%{status: :failed})

      summary = Tasks.summary()
      assert summary.queued == 2
      assert summary.processing == 1
      assert summary.completed == 3
      assert summary.failed == 1
    end

    test "returns zeros when empty" do
      assert Tasks.summary() == %{queued: 0, processing: 0, completed: 0, failed: 0}
    end
  end

  describe "transition_to_processing/1" do
    test "queued -> processing" do
      task = insert_task(%{status: :queued})
      assert {:ok, updated} = Tasks.transition_to_processing(task.id)
      assert updated.status == :processing
    end

    test "conflict if already processing" do
      task = insert_task(%{status: :processing})
      assert {:error, :conflict} = Tasks.transition_to_processing(task.id)
    end

    test "not found" do
      assert {:error, :not_found} = Tasks.transition_to_processing(Ecto.UUID.generate())
    end
  end

  describe "transition_to_completed/1" do
    test "processing -> completed" do
      task = insert_task(%{status: :processing})
      assert {:ok, updated} = Tasks.transition_to_completed(task.id)
      assert updated.status == :completed
    end

    test "conflict if queued" do
      task = insert_task(%{status: :queued})
      assert {:error, :conflict} = Tasks.transition_to_completed(task.id)
    end
  end

  describe "transition_to_failed_or_retry/2" do
    test "re-enqueues when attempts remain" do
      task = insert_task(%{status: :processing, max_attempts: 3})
      assert {:ok, updated} = Tasks.transition_to_failed_or_retry(task.id, 1)
      assert updated.status == :queued
    end

    test "fails when max_attempts exhausted" do
      task = insert_task(%{status: :processing, max_attempts: 3})
      assert {:ok, updated} = Tasks.transition_to_failed_or_retry(task.id, 3)
      assert updated.status == :failed
    end

    test "conflict if not processing" do
      task = insert_task(%{status: :queued, max_attempts: 3})
      assert {:error, :conflict} = Tasks.transition_to_failed_or_retry(task.id, 1)
    end
  end

  describe "attempt tracking" do
    test "records start" do
      task = insert_task()
      assert {:ok, attempt} = Tasks.record_attempt_start(task.id, 1)
      assert attempt.task_id == task.id
      assert attempt.attempt_number == 1
      assert attempt.status == "running"
      assert attempt.started_at != nil
    end

    test "records success" do
      task = insert_task()
      attempt = insert_attempt(task)

      assert {:ok, updated} = Tasks.record_attempt_success(attempt)
      assert updated.status == "succeeded"
      assert updated.completed_at != nil
      assert updated.duration_ms >= 0
    end

    test "records failure" do
      task = insert_task()
      attempt = insert_attempt(task)

      assert {:ok, updated} = Tasks.record_attempt_failure(attempt, "Something went wrong")
      assert updated.status == "failed"
      assert updated.error_message == "Something went wrong"
      assert updated.completed_at != nil
    end

    test "counts attempts" do
      task = insert_task()
      insert_attempt(task, %{attempt_number: 1})
      insert_attempt(task, %{attempt_number: 2})
      assert Tasks.count_attempts(task.id) == 2
    end
  end
end
