# frozen_string_literal: true

require "test_helper"

module Sidekiq
  class TestSidekiqIntegration < Minitest::Test
    # rubocop:disable Metrics/AbcSize, Metrics/MethodLength
    def test_install_registers_and_executes_real_sidekiq_middleware_chain
      config = ::Sidekiq::Config.new
      stats = ::Sidekiq::Ratomic::Stats.new

      ::Sidekiq::Ratomic.install!(
        config,
        probe: ::Sidekiq::Ratomic::Probe.new,
        stats: stats,
        sample_rate: 1.0
      )

      assert_includes config.server_middleware.entries.map(&:klass), ::Sidekiq::Ratomic::Middleware

      result = config.server_middleware.invoke(
        Object.new,
        { "class" => "IntegrationJob" },
        "default"
      ) { :done }

      assert_equal :done, result
      assert_equal 0, stats.get("jobs.active")
      assert_equal 1, stats.get("jobs.completed")
      assert_operator stats.get("workers.IntegrationJob.wall_time_ns"), :>=, 0
    end
    # rubocop:enable Metrics/AbcSize, Metrics/MethodLength
  end
end
