# frozen_string_literal: true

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
        @state_mutex = Mutex.new
        @state_condition = ConditionVariable.new
        @stopping = false
        @thread = nil
      end
      # rubocop:enable Metrics/MethodLength, Metrics/ParameterLists

      def start
        return self if @thread&.alive?

        @state_mutex.synchronize { @stopping = false }
        @thread = Thread.new do
          run
        end
        self
      end

      def stop
        return self unless @thread

        @state_mutex.synchronize do
          @stopping = true
          @state_condition.broadcast
        end
        @thread.join
        @thread = nil
        self
      end

      def running?
        @thread&.alive? == true
      end

      def sample(previous, current)
        record(previous, current)
        @history.last
      end

      private

      def run
        previous = @probe.snapshot
        loop do
          break if wait_for_sample

          current = @probe.snapshot
          record(previous, current)
          previous = current
        rescue StandardError => e
          log_error(e)
        end
      end

      def wait_for_sample
        @state_mutex.synchronize do
          @state_condition.wait(@state_mutex, @interval) unless @stopping
          @stopping
        end
      end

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
          notify(snapshot)
        else
          @reported = false
        end
      end
      # rubocop:enable Metrics/MethodLength

      def notify(snapshot)
        @on_contention&.call(snapshot)
      rescue StandardError => e
        log_error(e)
      end

      def log_error(error)
        return unless @logger

        message = "GVL contention monitor error: #{error.class}: #{error.message}"
        if @logger.respond_to?(:error)
          @logger.error(message)
        else
          @logger.warn(message)
        end
      end

      def sustained?
        @history.size == @consecutive_windows && @history.all? { |value| value >= @threshold }
      end
    end
  end
end
