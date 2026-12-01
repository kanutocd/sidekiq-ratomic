# frozen_string_literal: true

module Sidekiq
  module Ratomic
    # Thread-safe metric aggregation backed by Ratomic::Map.
    class Stats
      def initialize
        @values = ::Ratomic::Map.new
        @keys = []
        @keys_mutex = Mutex.new
      end

      def increment(key, by = 1)
        remember(key)
        @values.increment(key, by)
      end

      def decrement(key, by = 1)
        increment(key, -by)
      end

      def set(key, value)
        remember(key)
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
          @keys << key unless @keys.include?(key)
        end
      end
    end
  end
end
