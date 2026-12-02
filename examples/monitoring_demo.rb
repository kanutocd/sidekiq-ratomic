# frozen_string_literal: true

require "json"
require "logger"
require "optparse"
require "sidekiq/ratomic"

options = {
  wait_deltas: [0.8, 0.8, 0.8],
  threads: 2,
  interval: 1.0,
  threshold: 0.5,
  consecutive_windows: 2,
  sample_rate: 1.0,
  jobs: 10,
  provider: "synthetic",
  queue: "default",
  worker: "EvidenceJob"
}

OptionParser.new do |parser|
  parser.banner = "Usage: monitoring_demo.rb [options]"
  parser.on("--wait-deltas VALUES", "Comma-separated GVL wait deltas in seconds") do |value|
    options[:wait_deltas] = value.split(",").map(&:to_f)
  end
  parser.on("--threads COUNT", Integer, "Number of threads competing for the GVL") { |value| options[:threads] = value }
  parser.on("--interval SECONDS", Float, "Seconds represented by each sample window") do |value|
    options[:interval] = value
  end
  parser.on("--threshold RATIO", Float, "Contention ratio that triggers a report") do |value|
    options[:threshold] = value
  end
  parser.on("--windows COUNT", Integer, "Consecutive windows required to report") do |value|
    options[:consecutive_windows] = value
  end
  parser.on("--sample-rate RATIO", Float, "Job wall-time sampling rate") { |value| options[:sample_rate] = value }
  parser.on("--jobs COUNT", Integer, "Number of jobs to invoke concurrently") { |value| options[:jobs] = value }
  parser.on("--provider NAME", %w[synthetic gvltools], "Measurement provider (default: synthetic)") do |value|
    options[:provider] = value
  end
  parser.on("--queue NAME", "Queue name for the middleware sample") { |value| options[:queue] = value }
  parser.on("--worker NAME", "Worker class name for the middleware sample") { |value| options[:worker] = value }
  parser.on("-h", "--help", "Show this help") do
    puts parser
    exit
  end
end.parse!

raise ArgumentError, "--wait-deltas must contain at least one value" if options[:wait_deltas].empty?
raise ArgumentError, "--jobs must be positive" unless options[:jobs].positive?

def monotonic_time
  Process.clock_gettime(Process::CLOCK_MONOTONIC)
end

def run_gvl_workload(seconds, threads)
  deadline = monotonic_time + seconds
  workers = threads.times.map do
    Thread.new do
      loop do
        20_000.times { Integer.sqrt(123_456) }
        break if monotonic_time >= deadline
      end
    end
  end
  workers.each(&:join)
end

if options[:provider] == "gvltools"
  require "gvltools"
  GVLTools::GlobalTimer.enable if GVLTools::GlobalTimer.respond_to?(:enable)
  probe = ::Sidekiq::Ratomic::GvlToolsProbe.new(processor_count: options[:threads])
else
  wait_seconds = [0.0]
  options[:wait_deltas].each { |delta| wait_seconds << wait_seconds.last + delta }

  # Deterministic probe used to demonstrate the monitor calculations.
  class MonitoringDemoProbe < ::Sidekiq::Ratomic::Probe
    def initialize(wait_seconds, threads)
      super()
      @wait_seconds = wait_seconds.dup
      @threads = threads
    end

    def snapshot
      wait_seconds = @wait_seconds.shift || @wait_seconds.last
      Snapshot.new(wait_seconds: wait_seconds, threads: @threads)
    end
  end

  probe = MonitoringDemoProbe.new(wait_seconds, options[:threads])
end

stats = ::Sidekiq::Ratomic::Stats.new
reports = []
config = ::Sidekiq::Config.new
logger = Logger.new(File::NULL)
monitor = ::Sidekiq::Ratomic.install!(
  config,
  probe: probe,
  stats: stats,
  interval: options[:interval],
  threshold: options[:threshold],
  consecutive_windows: options[:consecutive_windows],
  sample_rate: options[:sample_rate],
  logger: logger
) { |report| reports << report }

job_threads = options[:jobs].times.map do |index|
  Thread.new do
    config.server_middleware.invoke(
      Object.new,
      { "class" => options[:worker], "jid" => "demo-#{index}" },
      options[:queue]
    ) { :completed }
  end
end
results = job_threads.map(&:value)

if options[:provider] == "gvltools"
  previous = probe.snapshot
  options[:consecutive_windows].times do |index|
    warn "gvltools window #{index + 1}/#{options[:consecutive_windows]}: running for #{options[:interval]}s"
    run_gvl_workload(options[:interval], options[:threads])
    current = probe.snapshot
    contention = monitor.sample(previous, current)
    warn "gvltools window #{index + 1}/#{options[:consecutive_windows]}: contention=#{contention.round(3)}"
    previous = current
  end
else
  snapshots = wait_seconds.map { probe.snapshot }
  snapshots.each_cons(2) { |previous, current| monitor.sample(previous, current) }
end

puts JSON.pretty_generate(
  settings: options,
  sidekiq_middleware_registered: config.server_middleware.entries.any? do |entry|
    entry.klass == ::Sidekiq::Ratomic::Middleware
  end,
  jobs_invoked: options[:jobs],
  job_results: results,
  contention_per_window: monitor.history,
  sustained_contention_callbacks: reports.size,
  callback_contention: reports.first&.fetch(:contention),
  metrics: stats.snapshot
)
