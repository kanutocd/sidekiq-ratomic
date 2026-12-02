# frozen_string_literal: true

require "test_helper"
require "open3"
require "tempfile"
require "timeout"

class TestSidekiqRedis < Minitest::Test
  REDIS_TEST_ENV = "SIDEKIQ_RATOMIC_REDIS"

  def setup
    skip "set #{REDIS_TEST_ENV}=1 to run Redis integration tests" unless ENV[REDIS_TEST_ENV] == "1"
  end

  # rubocop:disable Metrics/AbcSize, Metrics/MethodLength
  def test_sidekiq_process_executes_job_with_ratomic_installed
    redis_url = ENV.fetch("REDIS_URL", "redis://127.0.0.1:6379/15")
    queue = "ratomic-test-#{Process.pid}-#{object_id}"
    marker = Tempfile.new("sidekiq-ratomic-marker")
    marker.close
    log = Tempfile.new("sidekiq-ratomic-log")
    log.close

    configure_client(redis_url)
    pid = Process.spawn(
      { "REDIS_URL" => redis_url },
      "bundle", "exec", "sidekiq", "-r", example_app, "-q", queue, "-c", "1",
      out: log.path,
      err: log.path
    )

    ::Sidekiq::Client.push(
      "class" => "SidekiqRatomicExample::SmokeJob",
      "queue" => queue,
      "args" => [marker.path]
    )

    Timeout.timeout(15) { sleep 0.1 until File.read(marker.path) == "done" }
    assert_equal "done", File.read(marker.path)
  ensure
    Process.kill("TERM", pid) if pid
    Process.wait(pid) if pid
    marker&.unlink
    log&.unlink
  end
  # rubocop:enable Metrics/AbcSize, Metrics/MethodLength

  private

  def configure_client(redis_url)
    ::Sidekiq.configure_client { |config| config.redis = { url: redis_url } }
  end

  def example_app
    File.expand_path("../../examples/sidekiq_app.rb", __dir__)
  end
end
