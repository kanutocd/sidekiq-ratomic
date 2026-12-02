# frozen_string_literal: true

module Sidekiq
  module Ratomic
    # Collects job activity and sampled wall-time metrics.
    class Middleware
      include ::Sidekiq::ServerMiddleware if defined?(::Sidekiq::ServerMiddleware)

      def initialize(options = {}, stats: nil, sample_rate: 0.01, random: Random)
        stats ||= options.fetch(:stats)
        sample_rate = options.fetch(:sample_rate, sample_rate)
        random = options.fetch(:random, random)
        raise ArgumentError, "sample_rate must be between 0 and 1" unless sample_rate.between?(0.0, 1.0)

        @stats = stats
        @sample_rate = sample_rate
        @random = random
      end

      # rubocop:disable Metrics/AbcSize, Metrics/MethodLength
      def call(_worker, job, queue)
        queue_key = queue.to_s
        sampled = @random.rand < @sample_rate
        started_at = monotonic_time if sampled
        succeeded = false

        @stats.increment("jobs.active")
        @stats.increment("queues.#{queue_key}.active")
        result = yield
        succeeded = true
        result
      ensure
        @stats.decrement("jobs.active")
        @stats.decrement("queues.#{queue_key}.active")
        @stats.increment("jobs.finished")
        @stats.increment(succeeded ? "jobs.succeeded" : "jobs.failed")
        @stats.increment("jobs.completed") if succeeded

        if sampled && started_at
          elapsed_ns = ((monotonic_time - started_at) * 1_000_000_000).to_i
          worker_key = job.fetch("class", "unknown").to_s
          @stats.increment("jobs.sampled")
          @stats.increment("jobs.wall_time_ns", elapsed_ns)
          @stats.increment("workers.#{worker_key}.wall_time_ns", elapsed_ns)
        end
      end
      # rubocop:enable Metrics/AbcSize, Metrics/MethodLength

      private

      def monotonic_time
        Process.clock_gettime(Process::CLOCK_MONOTONIC)
      end
    end
  end
end
