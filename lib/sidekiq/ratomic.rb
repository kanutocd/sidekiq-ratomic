# frozen_string_literal: true

require "ratomic"
require "sidekiq"
require_relative "ratomic/version"
require_relative "ratomic/stats"
require_relative "ratomic/probe"
require_relative "ratomic/adapters"
require_relative "ratomic/middleware"
require_relative "ratomic/monitor"

module Sidekiq
  # Optional Sidekiq monitoring backed by Ratomic.
  module Ratomic
    class Error < StandardError; end

    class << self
      # rubocop:disable Metrics/MethodLength, Metrics/ParameterLists
      def install!(config, probe:, interval: 10, threshold: 0.30,
                   consecutive_windows: 3, sample_rate: 0.01,
                   stats: Stats.new, logger: nil, random: Random, &on_contention)
        raise ArgumentError, "probe must respond to #snapshot" unless probe.respond_to?(:snapshot)
        raise ArgumentError, "config must respond to #server_middleware" unless config.respond_to?(:server_middleware)
        raise ArgumentError, "config must respond to #on" unless config.respond_to?(:on)

        logger ||= defined?(::Sidekiq) && ::Sidekiq.respond_to?(:logger) ? ::Sidekiq.logger : nil
        monitor = Monitor.new(
          stats: stats,
          probe: probe,
          interval: interval,
          threshold: threshold,
          consecutive_windows: consecutive_windows,
          logger: logger,
          &on_contention
        )

        config.server_middleware do |chain|
          chain.add Middleware, stats: stats, sample_rate: sample_rate, random: random
        end

        config.on(:startup) { monitor.start }
        config.on(:shutdown) { monitor.stop }
        monitor
      end
      # rubocop:enable Metrics/MethodLength, Metrics/ParameterLists
    end
  end
end
