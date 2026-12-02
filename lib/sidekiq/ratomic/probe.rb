# frozen_string_literal: true

module Sidekiq
  module Ratomic
    # Adapter contract for thread-level GVL timing within a Sidekiq process.
    # Multi-Ractor applications need a probe with Ractor-aware measurements.
    class Probe
      Snapshot = Struct.new(:wait_seconds, :threads, keyword_init: true) do
        def initialize(wait_seconds:, threads:)
          wait_seconds = Float(wait_seconds)
          threads = Integer(threads)
          raise ArgumentError, "wait_seconds must be finite" unless wait_seconds.finite?
          raise ArgumentError, "threads must be positive" unless threads.positive?

          super
        end
      end

      def snapshot
        raise NotImplementedError, "implement #snapshot using a GVL timing provider"
      end

      def contention(previous, current, interval)
        raise ArgumentError, "interval must be positive" unless interval.to_f.positive?

        wait_delta = [current.wait_seconds - previous.wait_seconds, 0.0].max
        runnable_threads = [current.threads - 1, 1].max
        [[wait_delta / (interval * runnable_threads), 0.0].max, 1.0].min
      end
    end

    # Builds snapshots from a provider whose wait counter is cumulative.
    class ProviderProbe < Probe
      UNITS = {
        seconds: 1.0,
        milliseconds: 0.001,
        microseconds: 0.000001,
        nanoseconds: 0.000000001
      }.freeze

      def initialize(provider:, wait_reader:, thread_reader:, wait_unit: :seconds)
        super()
        @provider = provider
        @wait_reader = wait_reader
        @thread_reader = thread_reader
        @wait_scale = UNITS.fetch(wait_unit) do
          raise ArgumentError, "unsupported wait unit: #{wait_unit.inspect}"
        end
      end

      def snapshot
        Snapshot.new(
          wait_seconds: read(@wait_reader) * @wait_scale,
          threads: read(@thread_reader)
        )
      end

      private

      def read(reader)
        reader.respond_to?(:call) ? reader.call(@provider) : @provider.public_send(reader)
      end
    end
  end
end
