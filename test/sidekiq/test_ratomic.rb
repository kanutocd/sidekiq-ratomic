# frozen_string_literal: true

require "test_helper"

module Sidekiq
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

    def test_middleware_tracks_active_and_sampled_duration
      stats = ::Sidekiq::Ratomic::Stats.new
      middleware = ::Sidekiq::Ratomic::Middleware.new(stats: stats, sample_rate: 1.0)

      middleware.call(Object.new, { "class" => "ExampleJob" }, "default") { :done }

      assert_equal 0, stats.get("jobs.active")
      assert_equal 0, stats.get("queues.default.active")
      assert_equal 1, stats.get("jobs.completed")
      assert_operator stats.get("jobs.wall_time_ns"), :>=, 0
      assert_operator stats.get("workers.ExampleJob.wall_time_ns"), :>=, 0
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
  end
end
