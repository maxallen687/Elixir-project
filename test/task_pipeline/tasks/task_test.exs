defmodule TaskPipeline.Tasks.TaskTest do
  use TaskPipeline.DataCase, async: true

  alias TaskPipeline.Tasks.Task

  describe "create_changeset/2" do
    test "valid attrs" do
      attrs = %{
        title: "Import user data",
        type: "import",
        priority: "high",
        payload: %{"source" => "csv"},
        max_attempts: 5
      }

      changeset = Task.create_changeset(attrs)
      assert changeset.valid?
      assert get_change(changeset, :title) == "Import user data"
      assert get_change(changeset, :type) == :import
      assert get_change(changeset, :priority) == :high
      assert get_field(changeset, :status) == :queued
      assert get_change(changeset, :max_attempts) == 5
    end

    test "defaults priority to :normal" do
      attrs = %{title: "Test", type: "export", payload: %{"key" => "val"}}
      changeset = Task.create_changeset(attrs)
      assert changeset.valid?
      assert get_field(changeset, :priority) == :normal
    end

    test "defaults max_attempts to 3" do
      attrs = %{title: "Test", type: "report", payload: %{"key" => "val"}}
      changeset = Task.create_changeset(attrs)
      assert changeset.valid?
      assert get_field(changeset, :max_attempts) == 3
    end

    test "always forces status to :queued" do
      attrs = %{title: "Test", type: "cleanup", payload: %{}, status: "completed"}
      changeset = Task.create_changeset(attrs)
      assert get_field(changeset, :status) == :queued
    end

    test "requires title" do
      changeset = Task.create_changeset(%{type: "import", payload: %{}})
      refute changeset.valid?
      assert "can't be blank" in errors_on(changeset).title
    end

    test "requires type" do
      changeset = Task.create_changeset(%{title: "Test", payload: %{}})
      refute changeset.valid?
      assert "can't be blank" in errors_on(changeset).type
    end

    test "requires payload" do
      changeset = Task.create_changeset(%{title: "Test", type: "import"})
      refute changeset.valid?
      assert "can't be blank" in errors_on(changeset).payload
    end

    test "rejects invalid type" do
      changeset = Task.create_changeset(%{title: "Test", type: "invalid", payload: %{}})
      refute changeset.valid?
      assert "is invalid" in errors_on(changeset).type
    end

    test "rejects invalid priority" do
      changeset =
        Task.create_changeset(%{title: "Test", type: "import", priority: "urgent", payload: %{}})

      refute changeset.valid?
      assert "is invalid" in errors_on(changeset).priority
    end

    test "rejects title longer than 255 chars" do
      changeset =
        Task.create_changeset(%{title: String.duplicate("a", 256), type: "import", payload: %{}})

      refute changeset.valid?
      assert "should be at most 255 character(s)" in errors_on(changeset).title
    end

    test "rejects max_attempts <= 0" do
      changeset =
        Task.create_changeset(%{title: "T", type: "import", payload: %{}, max_attempts: 0})

      refute changeset.valid?
      assert "must be greater than 0" in errors_on(changeset).max_attempts
    end

    test "rejects max_attempts > 10" do
      changeset =
        Task.create_changeset(%{title: "T", type: "import", payload: %{}, max_attempts: 11})

      refute changeset.valid?
      assert "must be less than or equal to 10" in errors_on(changeset).max_attempts
    end

    test "accepts all valid types" do
      for type <- ~w(import export report cleanup) do
        changeset = Task.create_changeset(%{title: "Test", type: type, payload: %{}})
        assert changeset.valid?, "type '#{type}' should be valid"
      end
    end

    test "accepts all valid priorities" do
      for priority <- ~w(low normal high critical) do
        changeset =
          Task.create_changeset(%{
            title: "Test",
            type: "import",
            priority: priority,
            payload: %{}
          })

        assert changeset.valid?, "priority '#{priority}' should be valid"
      end
    end
  end

  describe "status_changeset/2" do
    test "allows queued -> processing" do
      changeset = Task.status_changeset(%Task{status: :queued}, :processing)
      assert changeset.valid?
    end

    test "allows processing -> completed" do
      changeset = Task.status_changeset(%Task{status: :processing}, :completed)
      assert changeset.valid?
    end

    test "allows processing -> queued (retry)" do
      changeset = Task.status_changeset(%Task{status: :processing}, :queued)
      assert changeset.valid?
    end

    test "allows processing -> failed" do
      changeset = Task.status_changeset(%Task{status: :processing}, :failed)
      assert changeset.valid?
    end

    test "rejects queued -> completed" do
      changeset = Task.status_changeset(%Task{status: :queued}, :completed)
      refute changeset.valid?
      assert "invalid transition from queued to completed" in errors_on(changeset).status
    end

    test "rejects queued -> failed" do
      changeset = Task.status_changeset(%Task{status: :queued}, :failed)
      refute changeset.valid?
    end

    test "completed is a terminal state" do
      for target <- [:queued, :processing, :failed] do
        changeset = Task.status_changeset(%Task{status: :completed}, target)
        refute changeset.valid?, "completed -> #{target} should be invalid"
      end
    end

    test "failed is a terminal state" do
      for target <- [:queued, :processing, :completed] do
        changeset = Task.status_changeset(%Task{status: :failed}, target)
        refute changeset.valid?, "failed -> #{target} should be invalid"
      end
    end
  end

  describe "sleep_duration/1" do
    test "returns value within the expected range for each priority" do
      ranges = %{
        critical: {1_000, 2_000},
        high: {2_000, 4_000},
        normal: {4_000, 6_000},
        low: {6_000, 8_000}
      }

      for {priority, {min, max}} <- ranges, _ <- 1..20 do
        duration = Task.sleep_duration(priority)

        assert duration >= min and duration <= max,
               "#{priority}: got #{duration}, expected #{min}..#{max}"
      end
    end
  end

  describe "priority_weight/1" do
    test "critical < high < normal < low" do
      assert Task.priority_weight(:critical) < Task.priority_weight(:high)
      assert Task.priority_weight(:high) < Task.priority_weight(:normal)
      assert Task.priority_weight(:normal) < Task.priority_weight(:low)
    end
  end
end
