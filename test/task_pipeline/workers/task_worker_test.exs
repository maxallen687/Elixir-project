defmodule TaskPipeline.Workers.TaskWorkerTest do
  use TaskPipeline.DataCase, async: true
  use Oban.Testing, repo: TaskPipeline.Repo

  alias TaskPipeline.Workers.TaskWorker

  import TaskPipeline.TaskFixtures

  describe "enqueuing" do
    test "enqueues with correct args" do
      task = insert_task(%{priority: :high})

      args = %{"task_id" => task.id, "priority" => "high", "type" => "import"}
      assert {:ok, _job} = Oban.insert(TaskWorker.new(args, queue: :default, max_attempts: 3))
      assert_enqueued(worker: TaskWorker, args: %{"task_id" => task.id})
    end

    test "critical tasks use the critical queue" do
      task = insert_task(%{priority: :critical})

      args = %{"task_id" => task.id, "priority" => "critical", "type" => "import"}
      assert {:ok, _} = Oban.insert(TaskWorker.new(args, queue: :critical, max_attempts: 3))
      assert_enqueued(worker: TaskWorker, queue: :critical)
    end
  end

  describe "perform/1" do
    test "discards when task not found" do
      job =
        build_job(%{
          "task_id" => Ecto.UUID.generate(),
          "priority" => "normal",
          "type" => "import"
        })

      assert :discard == TaskWorker.perform(job)
    end

    test "discards when task not in queued state" do
      task = insert_task(%{status: :completed})

      job = build_job(%{"task_id" => task.id, "priority" => "normal", "type" => "import"})
      assert :discard == TaskWorker.perform(job)
    end
  end

  defp build_job(args) do
    %Oban.Job{
      id: System.unique_integer([:positive]),
      args: args,
      attempt: 1,
      max_attempts: 3,
      worker: to_string(TaskWorker),
      queue: "default"
    }
  end
end
