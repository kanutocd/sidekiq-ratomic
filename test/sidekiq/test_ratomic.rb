# frozen_string_literal: true

require "test_helper"

module Sidekiq
  # rubocop:disable Metrics/ClassLength
  class TestRatomic < Minitest::Test
    def test_that_it_has_a_version_number
      refute_nil ::Sidekiq::Ratomic::VERSION
    end

    def test_stats_aggregate_with_ratomic
      stats = ::Sidekiq::Ratomic::Stats.new

      stats.increment("jobs", 2)
      stats.decrement("jobs")
      stats.set("active", 3)

      assert_equal 1, stats.get("jobs")
      assert_equal({ "jobs" => 1, "active" => 3 }, stats.snapshot)
    end

    def test_stats_bounds_retained_metric_keys
      stats = ::Sidekiq::Ratomic::Stats.new(max_keys: 1)

      assert_equal 1, stats.increment("first")
      assert_nil stats.increment("second")
      assert_equal({ "first" => 1 }, stats.snapshot)
    end

    def test_probe_snapshot_validates_measurement_shape
      snapshot = ::Sidekiq::Ratomic::Probe::Snapshot.new(wait_seconds: 1, threads: 2)

      assert_equal 1.0, snapshot.wait_seconds
      assert_equal 2, snapshot.threads
      assert_raises(ArgumentError) { ::Sidekiq::Ratomic::Probe::Snapshot.new(wait_seconds: Float::NAN, threads: 2) }
      assert_raises(ArgumentError) { ::Sidekiq::Ratomic::Probe::Snapshot.new(wait_seconds: 0, threads: 0) }
    end

    def test_probe_contention_clamps_and_handles_single_thread
      probe = ::Sidekiq::Ratomic::Probe.new
      previous = ::Sidekiq::Ratomic::Probe::Snapshot.new(wait_seconds: 2, threads: 1)
      current = ::Sidekiq::Ratomic::Probe::Snapshot.new(wait_seconds: 4, threads: 1)

      assert_equal 1.0, probe.contention(previous, current, 1)
      assert_equal 0.0, probe.contention(current, previous, 1)
      assert_raises(ArgumentError) { probe.contention(previous, current, 0) }
    end

    def test_provider_probe_converts_cumulative_nanoseconds
      provider = Struct.new(:wait, :threads).new(2_000_000_000, 4)
      probe = ::Sidekiq::Ratomic::ProviderProbe.new(
        provider: provider,
        wait_reader: :wait,
        thread_reader: :threads,
        wait_unit: :nanoseconds
      )

      snapshot = probe.snapshot

      assert_in_delta 2.0, snapshot.wait_seconds
      assert_equal 4, snapshot.threads
    end

    def test_gvltools_probe_reads_global_timer_and_explicit_processor_count
      timer = Module.new
      timer.define_singleton_method(:monotonic_time) { 3_000_000_000 }
      provider = Module.new
      provider.const_set(:GlobalTimer, timer)

      snapshot = ::Sidekiq::Ratomic::GvlToolsProbe.new(provider: provider, processor_count: 4).snapshot

      assert_in_delta 3.0, snapshot.wait_seconds
      assert_equal 4, snapshot.threads
    end

    def test_gvltools_probe_reads_processor_count_from_capsule
      timer = Module.new
      timer.define_singleton_method(:monotonic_time) { 0 }
      provider = Module.new
      provider.const_set(:GlobalTimer, timer)
      capsule = Struct.new(:concurrency).new(6)

      snapshot = ::Sidekiq::Ratomic::GvlToolsProbe.new(provider: provider, capsule: capsule).snapshot

      assert_equal 6, snapshot.threads
    end

    def test_gvltools_probe_requires_explicit_processor_count
      provider = Module.new
      assert_raises(ArgumentError) { ::Sidekiq::Ratomic::GvlToolsProbe.new(provider: provider) }
    end

    def test_gvl_metrics_callback_aggregates_provider_payload
      stats = ::Sidekiq::Ratomic::Stats.new
      callback = ::Sidekiq::Ratomic::GvlMetricsCallback.new(stats: stats)

      callback.call(10_000, 7_000, 2_000, 1_000, queue: "cpu", job_class: "CpuJob")

      assert_equal 1, stats.get("gvl.provider.samples")
      assert_in_delta 0.000001, stats.get("gvl.provider.wait_seconds")
      assert_equal "cpu", stats.get("gvl.provider.last_queue")
      assert_equal "CpuJob", stats.get("gvl.provider.last_job_class")
    end

    def test_ratomic_map_is_shared_across_threads
      map = ::Ratomic::Map.new
      threads = 4.times.map do
        Thread.new do
          100.times { map.increment("thread_updates") }
        end
      end

      threads.each(&:join)

      assert_equal 400, map["thread_updates"]
    end

    def test_ratomic_map_is_shareable_with_a_ractor
      map = ::Ratomic::Map.new

      assert Ractor.shareable?(map)

      ractor = Ractor.new(map) do |shared_map|
        shared_map.increment("ractor_updates")
      end
      ractor.join

      assert_equal 1, map["ractor_updates"]
    end

    # rubocop:disable Metrics/AbcSize, Metrics/MethodLength
    def test_middleware_tracks_active_and_sampled_duration
      stats = ::Sidekiq::Ratomic::Stats.new
      middleware = ::Sidekiq::Ratomic::Middleware.new(stats: stats, sample_rate: 1.0)

      middleware.call(Object.new, { "class" => "ExampleJob" }, "default") { :done }

      assert_equal 0, stats.get("jobs.active")
      assert_equal 0, stats.get("queues.default.active")
      assert_equal 1, stats.get("jobs.completed")
      assert_equal 1, stats.get("jobs.finished")
      assert_equal 1, stats.get("jobs.succeeded")
      assert_nil stats.get("jobs.failed")
      assert_equal 1, stats.get("jobs.sampled")
      assert_operator stats.get("jobs.wall_time_ns"), :>=, 0
      assert_operator stats.get("workers.ExampleJob.wall_time_ns"), :>=, 0
    end
    # rubocop:enable Metrics/AbcSize, Metrics/MethodLength

    def test_middleware_counts_failed_jobs_without_swallowing_error
      stats = ::Sidekiq::Ratomic::Stats.new
      middleware = ::Sidekiq::Ratomic::Middleware.new(stats: stats, sample_rate: 0.0)

      assert_raises(RuntimeError) do
        middleware.call(Object.new, { "class" => "ExampleJob" }, "default") { raise "failure" }
      end

      assert_equal 1, stats.get("jobs.finished")
      assert_nil stats.get("jobs.succeeded")
      assert_equal 1, stats.get("jobs.failed")
      assert_nil stats.get("jobs.completed")
    end

    # rubocop:disable Metrics/AbcSize, Metrics/MethodLength
    def test_monitor_reports_after_sustained_contention
      stats = ::Sidekiq::Ratomic::Stats.new
      probe = FakeProbe.new([0.0, 0.4, 0.8])
      reports = []
      monitor = ::Sidekiq::Ratomic::Monitor.new(
        stats: stats,
        probe: probe,
        interval: 10,
        threshold: 0.3,
        consecutive_windows: 2
      ) { |report| reports << report }

      first = probe.snapshot
      second = probe.snapshot
      third = probe.snapshot
      monitor.sample(first, second)
      monitor.sample(second, third)
      monitor.sample(third, ::Sidekiq::Ratomic::Probe::Snapshot.new(wait_seconds: 1.2, threads: 2))

      assert_equal 1, reports.size
      assert_in_delta 0.4, reports.first[:contention], 0.0001
      assert_in_delta 0.4, stats.get("gvl.contention"), 0.0001
    end

    def test_monitor_recovers_and_reports_a_later_contention_episode
      stats = ::Sidekiq::Ratomic::Stats.new
      reports = []
      monitor = ::Sidekiq::Ratomic::Monitor.new(
        stats: stats,
        probe: FakeProbe.new([0.0]),
        interval: 1,
        threshold: 0.3,
        consecutive_windows: 1
      ) { |report| reports << report }

      base = ::Sidekiq::Ratomic::Probe::Snapshot.new(wait_seconds: 0, threads: 2)
      high = ::Sidekiq::Ratomic::Probe::Snapshot.new(wait_seconds: 1, threads: 2)
      low = ::Sidekiq::Ratomic::Probe::Snapshot.new(wait_seconds: 1, threads: 2)
      monitor.sample(base, high)
      monitor.sample(high, low)
      monitor.sample(low, ::Sidekiq::Ratomic::Probe::Snapshot.new(wait_seconds: 2, threads: 2))

      assert_equal 2, reports.size
    end

    def test_monitor_callback_failure_does_not_escape_sampling
      stats = ::Sidekiq::Ratomic::Stats.new
      logger = FakeLogger.new
      monitor = ::Sidekiq::Ratomic::Monitor.new(
        stats: stats,
        probe: FakeProbe.new([0.0]),
        interval: 1,
        threshold: 0.3,
        consecutive_windows: 1,
        logger: logger
      ) { raise "callback failure" }

      base = ::Sidekiq::Ratomic::Probe::Snapshot.new(wait_seconds: 0, threads: 2)
      high = ::Sidekiq::Ratomic::Probe::Snapshot.new(wait_seconds: 1, threads: 2)

      assert_equal 1.0, monitor.sample(base, high)
      assert_equal 1, logger.errors.size
    end

    def test_monitor_stops_without_timeout_thread_leak
      monitor = ::Sidekiq::Ratomic::Monitor.new(
        stats: ::Sidekiq::Ratomic::Stats.new,
        probe: FakeProbe.new([0.0]),
        interval: 60,
        threshold: 0.3,
        consecutive_windows: 1
      )

      monitor.start
      assert monitor.running?
      monitor.stop

      refute monitor.running?
    end
    # rubocop:enable Metrics/AbcSize, Metrics/MethodLength

    def test_install_registers_middleware_and_lifecycle_hooks
      config = FakeConfig.new
      probe = FakeProbe.new([0.0])

      monitor = ::Sidekiq::Ratomic.install!(config, probe: probe)

      assert_equal ::Sidekiq::Ratomic::Middleware, config.middleware_class
      assert_equal %i[startup shutdown], config.events.keys
      assert_instance_of ::Sidekiq::Ratomic::Monitor, monitor
    end

    class FakeProbe
      def initialize(values)
        @values = values
      end

      def snapshot
        value = @values.shift || 0.0
        ::Sidekiq::Ratomic::Probe::Snapshot.new(wait_seconds: value, threads: 2)
      end

      def contention(previous, current, _interval)
        current.wait_seconds - previous.wait_seconds
      end
    end

    class FakeConfig
      attr_reader :events, :middleware_class

      def initialize
        @events = {}
      end

      def server_middleware
        yield self
      end

      def add(klass, **_options)
        @middleware_class = klass
      end

      def on(event, &block)
        @events[event] = block
      end
    end

    class FakeLogger
      attr_reader :errors

      def initialize
        @errors = []
      end

      def error(message)
        @errors << message
      end

      def warn(_message)
        nil
      end
    end
  end
  # rubocop:enable Metrics/ClassLength
end
