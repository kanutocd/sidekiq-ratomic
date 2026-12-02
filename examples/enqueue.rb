# frozen_string_literal: true

require "sidekiq"
require_relative "sidekiq_app"

::Sidekiq.configure_client do |config|
  config.redis = { url: ENV.fetch("REDIS_URL", "redis://127.0.0.1:6379/15") }
end

marker_path = ENV.fetch("SMOKE_MARKER", "/tmp/sidekiq-ratomic-smoke")
::Sidekiq::Client.push(
  "class" => "SidekiqRatomicExample::SmokeJob",
  "queue" => ENV.fetch("SIDEKIQ_QUEUE", "default"),
  "args" => [marker_path]
)
puts "Enqueued smoke job; waiting for #{marker_path}"
