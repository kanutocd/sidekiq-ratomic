# frozen_string_literal: true

require "sidekiq/ratomic"

module SidekiqRatomicExample
  # Minimal probe used by the manual smoke application.
  class Probe < ::Sidekiq::Ratomic::Probe
    def snapshot
      Snapshot.new(wait_seconds: 0.0, threads: Thread.list.size)
    end
  end

  # Job used to verify that a real Sidekiq process can execute middleware.
  class SmokeJob
    include ::Sidekiq::Job

    def perform(marker_path)
      puts "marker_path: #{marker_path.inspect}"
      File.write(marker_path, "done")
    end
  end

  STATS = ::Sidekiq::Ratomic::Stats.new
end

::Sidekiq.configure_server do |config|
  config.redis = { url: ENV.fetch("REDIS_URL", "redis://127.0.0.1:6379/15") }
  ::Sidekiq::Ratomic.install!(
    config,
    probe: SidekiqRatomicExample::Probe.new,
    stats: SidekiqRatomicExample::STATS,
    sample_rate: 1.0
  )
end
