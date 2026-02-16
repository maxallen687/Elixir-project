defmodule TaskPipeline.Metrics.MetricsServerTest do
  use ExUnit.Case, async: true

  alias TaskPipeline.Metrics.MetricsServer

  setup do
    name = :"metrics_#{System.unique_integer([:positive])}"
    {:ok, _pid} = MetricsServer.start_link(name: name)
    %{server: name}
  end

  test "starts with zeroed metrics", %{server: server} do
    metrics = MetricsServer.get_metrics(server)

    assert metrics.total_completed == 0
    assert metrics.total_failed == 0
    assert metrics.total_processed == 0
    assert metrics.avg_processing_time_ms == nil
    assert metrics.throughput_per_minute == 0
    assert metrics.failure_rate == 0.0
  end

  test "tracks completions", %{server: server} do
    MetricsServer.record_completion(1000, server)
    MetricsServer.record_completion(2000, server)
    Process.sleep(10)

    metrics = MetricsServer.get_metrics(server)
    assert metrics.total_completed == 2
    assert metrics.total_processed == 2
    assert metrics.total_failed == 0
  end

  test "EMA for avg processing time", %{server: server} do
    MetricsServer.record_completion(1000, server)
    Process.sleep(10)
    assert MetricsServer.get_metrics(server).avg_processing_time_ms == 1000

    MetricsServer.record_completion(3000, server)
    Process.sleep(10)

    # EMA: 0.1 * 3000 + 0.9 * 1000 = 1200
    assert MetricsServer.get_metrics(server).avg_processing_time_ms == 1200
  end

  test "throughput window", %{server: server} do
    for _ <- 1..5, do: MetricsServer.record_completion(1000, server)
    Process.sleep(10)

    assert MetricsServer.get_metrics(server).throughput_per_minute == 5
  end

  test "failure tracking and rate", %{server: server} do
    for _ <- 1..3, do: MetricsServer.record_completion(1000, server)
    for _ <- 1..2, do: MetricsServer.record_failure(1000, server)
    Process.sleep(10)

    metrics = MetricsServer.get_metrics(server)
    assert metrics.total_failed == 2
    assert metrics.total_processed == 5
    assert metrics.failure_rate == 40.0
  end

  test "reset clears everything", %{server: server} do
    MetricsServer.record_completion(1000, server)
    MetricsServer.record_failure(2000, server)
    Process.sleep(10)

    MetricsServer.reset(server)
    metrics = MetricsServer.get_metrics(server)

    assert metrics.total_completed == 0
    assert metrics.total_failed == 0
    assert metrics.avg_processing_time_ms == nil
  end
end
