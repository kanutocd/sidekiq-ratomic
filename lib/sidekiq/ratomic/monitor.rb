# frozen_string_literal: true

require "timeout"

module Sidekiq
  module Ratomic
    # Debounces GVL contention samples and reports sustained contention.
    class Monitor
      attr_reader :history

      # rubocop:disable Metrics/MethodLength, Metrics/ParameterLists
      def initialize(stats:, probe:, interval:, threshold:, consecutive_windows:, logger: nil, &on_contention)
        raise ArgumentError, "interval must be positive" unless interval.positive?
        raise ArgumentError, "threshold must be between 0 and 1" unless threshold.between?(0.0, 1.0)
        raise ArgumentError, "consecutive_windows must be positive" unless consecutive_windows.positive?

        @stats = stats
        @probe = probe
        @interval = interval
        @threshold = threshold
        @consecutive_windows = consecutive_windows
        @logger = logger
        @on_contention = on_contention
        @history = []
        @reported = false
        @wake = Queue.new
        @thread = nil
      end
      # rubocop:enable Metrics/MethodLength, Metrics/ParameterLists

      # rubocop:disable Metrics/MethodLength
      def start
        return self if @thread&.alive?

        @thread = Thread.new do
          previous = @probe.snapshot
          loop do
            begin
              break if Timeout.timeout(@interval) { @wake.pop } == :stop
            rescue Timeout::Error
              # Take the next measurement after the interval expires.
            end

            current = @probe.snapshot
            record(previous, current)
            previous = current
          end
        end
        self
      end
      # rubocop:enable Metrics/MethodLength

      def stop
        return self unless @thread

        @wake << :stop
        @thread.join
        @thread = nil
        self
      end

      def sample(previous, current)
        record(previous, current)
        @history.last
      end

      private

      # rubocop:disable Metrics/MethodLength
      def record(previous, current)
        value = @probe.contention(previous, current, @interval)
        @history << value
        @history.shift while @history.size > @consecutive_windows

        snapshot = {
          contention: value,
          history: @history.dup,
          active_jobs: @stats.get("jobs.active") || 0,
          metrics: @stats.snapshot
        }
        @stats.set("gvl.contention", value)

        if sustained?
          return if @reported

          @reported = true
          @logger&.warn("Sustained GVL contention: #{value.round(3)}")
          @on_contention&.call(snapshot)
        else
          @reported = false
        end
      end
      # rubocop:enable Metrics/MethodLength

      def sustained?
        @history.size == @consecutive_windows && @history.all? { |value| value >= @threshold }
      end
    end
  end
end
