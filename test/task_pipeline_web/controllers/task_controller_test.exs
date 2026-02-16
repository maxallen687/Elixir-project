defmodule TaskPipelineWeb.TaskControllerTest do
  use TaskPipelineWeb.ConnCase, async: true
  use Oban.Testing, repo: TaskPipeline.Repo

  import TaskPipeline.TaskFixtures

  describe "POST /api/tasks" do
    test "creates task and returns 201", %{conn: conn} do
      params = %{
        "task" => %{
          "title" => "Import user data",
          "type" => "import",
          "priority" => "high",
          "payload" => %{"source" => "csv"},
          "max_attempts" => 5
        }
      }

      conn = post(conn, ~p"/api/tasks", params)
      assert %{"data" => data} = json_response(conn, 201)

      assert data["title"] == "Import user data"
      assert data["type"] == "import"
      assert data["priority"] == "high"
      assert data["status"] == "queued"
      assert data["max_attempts"] == 5
      assert data["id"] != nil

      assert_enqueued(worker: TaskPipeline.Workers.TaskWorker)
    end

    test "applies defaults for minimal params", %{conn: conn} do
      params = %{
        "task" => %{
          "title" => "Simple task",
          "type" => "export",
          "payload" => %{"format" => "json"}
        }
      }

      conn = post(conn, ~p"/api/tasks", params)
      data = json_response(conn, 201)["data"]

      assert data["priority"] == "normal"
      assert data["max_attempts"] == 3
      assert data["status"] == "queued"
    end

    test "422 for missing required fields", %{conn: conn} do
      conn = post(conn, ~p"/api/tasks", %{"task" => %{}})
      assert %{"error" => error} = json_response(conn, 422)

      assert error["status"] == 422
      assert error["message"] == "Validation failed"
      assert error["details"]["title"] != nil
      assert error["details"]["type"] != nil
      assert error["details"]["payload"] != nil
    end

    test "422 for invalid type", %{conn: conn} do
      params = %{"task" => %{"title" => "T", "type" => "bogus", "payload" => %{}}}
      conn = post(conn, ~p"/api/tasks", params)
      assert json_response(conn, 422)
    end

    test "400 when task key is missing", %{conn: conn} do
      conn = post(conn, ~p"/api/tasks", %{"title" => "Missing wrapper"})
      assert %{"error" => %{"status" => 400}} = json_response(conn, 400)
    end

    test "sets Location header", %{conn: conn} do
      params = %{"task" => %{"title" => "T", "type" => "report", "payload" => %{}}}
      conn = post(conn, ~p"/api/tasks", params)
      assert [location] = get_resp_header(conn, "location")
      assert location =~ "/api/tasks/"
    end
  end

  describe "GET /api/tasks" do
    test "empty list", %{conn: conn} do
      conn = get(conn, ~p"/api/tasks")
      assert %{"data" => [], "meta" => meta} = json_response(conn, 200)
      assert meta["count"] == 0
      assert meta["has_next"] == false
    end

    test "sorted by priority then newest", %{conn: conn} do
      t1 = insert_task(%{priority: :low, inserted_at: ~U[2026-01-01 12:00:00.000000Z]})
      t2 = insert_task(%{priority: :critical, inserted_at: ~U[2026-01-01 11:00:00.000000Z]})
      _t3 = insert_task(%{priority: :normal, inserted_at: ~U[2026-01-01 13:00:00.000000Z]})

      conn = get(conn, ~p"/api/tasks")
      ids = json_response(conn, 200)["data"] |> Enum.map(& &1["id"])

      assert hd(ids) == t2.id
      assert List.last(ids) == t1.id
    end

    test "filters by status", %{conn: conn} do
      insert_task(%{status: :queued})
      insert_task(%{status: :completed})

      conn = get(conn, ~p"/api/tasks?status=completed")
      data = json_response(conn, 200)["data"]
      assert length(data) == 1
      assert hd(data)["status"] == "completed"
    end

    test "filters by type", %{conn: conn} do
      insert_task(%{type: :import})
      insert_task(%{type: :export})

      conn = get(conn, ~p"/api/tasks?type=export")
      data = json_response(conn, 200)["data"]
      assert length(data) == 1
      assert hd(data)["type"] == "export"
    end

    test "filters by priority", %{conn: conn} do
      insert_task(%{priority: :low})
      insert_task(%{priority: :critical})

      conn = get(conn, ~p"/api/tasks?priority=critical")
      data = json_response(conn, 200)["data"]
      assert length(data) == 1
      assert hd(data)["priority"] == "critical"
    end

    test "limit param", %{conn: conn} do
      for _ <- 1..5, do: insert_task()

      conn = get(conn, ~p"/api/tasks?limit=2")
      resp = json_response(conn, 200)
      assert length(resp["data"]) == 2
      assert resp["meta"]["has_next"] == true
      assert resp["meta"]["next_cursor"] != nil
    end

    test "cursor-based pagination", %{conn: conn} do
      for _ <- 1..5, do: insert_task()

      conn1 = get(conn, ~p"/api/tasks?limit=2")
      %{"data" => page1, "meta" => meta1} = json_response(conn1, 200)
      assert length(page1) == 2
      assert meta1["has_next"]

      conn2 = get(conn, "/api/tasks?limit=2&cursor=#{meta1["next_cursor"]}")
      %{"data" => page2} = json_response(conn2, 200)
      assert length(page2) == 2

      page1_ids = MapSet.new(Enum.map(page1, & &1["id"]))
      page2_ids = MapSet.new(Enum.map(page2, & &1["id"]))
      assert MapSet.disjoint?(page1_ids, page2_ids)
    end

    test "multiple filters combined", %{conn: conn} do
      insert_task(%{status: :queued, type: :import, priority: :high})
      insert_task(%{status: :completed, type: :import, priority: :high})
      insert_task(%{status: :queued, type: :export, priority: :high})

      conn = get(conn, ~p"/api/tasks?status=queued&type=import")
      assert length(json_response(conn, 200)["data"]) == 1
    end
  end

  describe "GET /api/tasks/:id" do
    test "returns task with attempts", %{conn: conn} do
      task = insert_task(%{payload: %{"source" => "test"}})
      insert_attempt(task, %{attempt_number: 1, status: "succeeded"})

      conn = get(conn, ~p"/api/tasks/#{task.id}")
      data = json_response(conn, 200)["data"]

      assert data["id"] == task.id
      assert data["payload"] == %{"source" => "test"}
      assert length(data["attempts"]) == 1
      assert hd(data["attempts"])["status"] == "succeeded"
    end

    test "404 for missing task", %{conn: conn} do
      conn = get(conn, ~p"/api/tasks/#{Ecto.UUID.generate()}")
      assert %{"error" => %{"status" => 404}} = json_response(conn, 404)
    end
  end

  describe "GET /api/tasks/summary" do
    test "aggregate counts", %{conn: conn} do
      insert_task(%{status: :queued})
      insert_task(%{status: :queued})
      insert_task(%{status: :processing})
      insert_task(%{status: :completed})
      insert_task(%{status: :completed})
      insert_task(%{status: :completed})
      insert_task(%{status: :failed})

      conn = get(conn, ~p"/api/tasks/summary")
      data = json_response(conn, 200)["data"]

      assert data["queued"] == 2
      assert data["processing"] == 1
      assert data["completed"] == 3
      assert data["failed"] == 1
    end

    test "zeros when empty", %{conn: conn} do
      conn = get(conn, ~p"/api/tasks/summary")
      data = json_response(conn, 200)["data"]

      assert data == %{"queued" => 0, "processing" => 0, "completed" => 0, "failed" => 0}
    end
  end

  describe "GET /api/tasks/metrics" do
    test "returns metric keys", %{conn: conn} do
      conn = get(conn, ~p"/api/tasks/metrics")
      data = json_response(conn, 200)["data"]

      assert Map.has_key?(data, "total_completed")
      assert Map.has_key?(data, "total_failed")
      assert Map.has_key?(data, "total_processed")
      assert Map.has_key?(data, "avg_processing_time_ms")
      assert Map.has_key?(data, "throughput_per_minute")
      assert Map.has_key?(data, "failure_rate")
    end
  end
end
