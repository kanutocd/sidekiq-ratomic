# frozen_string_literal: true

module Sidekiq
  module Ratomic
    # Adapter for Shopify's optional gvltools gem.
    class GvlToolsProbe < ProviderProbe
      def initialize(provider: nil, capsule: nil, processor_count: nil)
        provider = resolve_provider(provider)
        processor_count = resolve_processor_count(capsule, processor_count)

        super(
          provider: provider,
          wait_reader: ->(gvltools) { gvltools.const_get(:GlobalTimer).monotonic_time },
          thread_reader: ->(_gvltools) { processor_count.respond_to?(:call) ? processor_count.call : processor_count },
          wait_unit: :nanoseconds
        )
      end

      private

      def resolve_provider(provider)
        provider ||= defined?(::GVLTools) ? ::GVLTools : nil
        raise LoadError, "gvltools is required for GvlToolsProbe" unless provider

        provider
      end

      def resolve_processor_count(capsule, processor_count)
        raise ArgumentError, "provide capsule or processor_count, not both" if capsule && processor_count
        return -> { capsule.concurrency } if capsule

        raise ArgumentError, "processor_count or capsule is required" unless processor_count

        processor_count
      end
    end

    # Adapter for timing providers with application-specific APIs.
    # Readers may be method names or callables receiving the provider.
    class GvlTimingProbe < ProviderProbe
      def initialize(provider:, wait_reader:, thread_reader:, wait_unit: :nanoseconds)
        super
      end
    end

    # Aggregates callback payloads from gvl_metrics_middleware-like providers.
    # These values are job-scoped provider measurements, not process-wide probe
    # snapshots and should not be passed to Monitor as if they were equivalent.
    class GvlMetricsCallback
      def initialize(stats:, wait_unit: :nanoseconds)
        @stats = stats
        @wait_scale = ProviderProbe::UNITS.fetch(wait_unit) do
          raise ArgumentError, "unsupported wait unit: #{wait_unit.inspect}"
        end
      end

      # rubocop:disable Metrics/AbcSize
      def call(total, running, io_wait, gvl_wait, options = {})
        options = options.to_h
        wait_seconds = Float(gvl_wait) * @wait_scale

        @stats.increment("gvl.provider.samples")
        @stats.increment("gvl.provider.wait_seconds", wait_seconds)
        @stats.increment("gvl.provider.io_wait_seconds", Float(io_wait) * @wait_scale)
        @stats.set("gvl.provider.last_total_seconds", Float(total) * @wait_scale)
        @stats.set("gvl.provider.last_running_seconds", Float(running) * @wait_scale)
        @stats.set("gvl.provider.last_wait_seconds", wait_seconds)
        @stats.set("gvl.provider.last_queue", options[:queue].to_s) if options.key?(:queue)
        @stats.set("gvl.provider.last_job_class", options[:job_class].to_s) if options.key?(:job_class)
      end
      # rubocop:enable Metrics/AbcSize
    end
  end
end
