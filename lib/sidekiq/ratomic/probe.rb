# frozen_string_literal: true

module Sidekiq
  module Ratomic
    # Adapter contract for thread-level GVL timing within a Sidekiq process.
    # Multi-Ractor applications need a probe with Ractor-aware measurements.
    class Probe
      Snapshot = Struct.new(:wait_seconds, :threads, keyword_init: true)

      def snapshot
        raise NotImplementedError, "implement #snapshot using a GVL timing provider"
      end

      def contention(previous, current, interval)
        wait_delta = [current.wait_seconds - previous.wait_seconds, 0.0].max
        runnable_threads = [current.threads - 1, 1].max
        [[wait_delta / (interval * runnable_threads), 0.0].max, 1.0].min
      end
    end
  end
end
