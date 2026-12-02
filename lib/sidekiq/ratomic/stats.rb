# frozen_string_literal: true

module Sidekiq
  module Ratomic
    # Thread-safe metric aggregation backed by Ratomic::Map.
    class Stats
      DEFAULT_MAX_KEYS = 1_024

      def initialize(max_keys: DEFAULT_MAX_KEYS)
        raise ArgumentError, "max_keys must be positive" unless max_keys.positive?

        @values = ::Ratomic::Map.new
        @keys = []
        @keys_mutex = Mutex.new
        @max_keys = max_keys
      end

      def increment(key, by = 1)
        return unless remember(key)

        @values.increment(key, by)
      end

      def decrement(key, by = 1)
        increment(key, -by)
      end

      def set(key, value)
        return unless remember(key)

        @values[key] = value
      end

      def get(key)
        @values[key]
      end

      def snapshot
        keys = @keys_mutex.synchronize { @keys.dup }
        keys.to_h { |key| [key, @values[key]] }
      end

      private

      def remember(key)
        @keys_mutex.synchronize do
          return true if @keys.include?(key)
          return false if @keys.size >= @max_keys

          @keys << key
          true
        end
      end
    end
  end
end
