# Sidekiq::Ratomic

Optional GVL contention monitoring for Sidekiq using Ratomic.

## Installation

```bash
bundle add sidekiq-ratomic
```

## Usage

Provide a probe backed by a GVL timing implementation, then install the monitor
in the Sidekiq server configuration:

```ruby
require "sidekiq/ratomic"

Sidekiq.configure_server do |config|
  Sidekiq::Ratomic.install!(config, probe: MyGvlProbe.new) do |report|
    Sidekiq.logger.warn("GVL contention: #{report[:contention]}")
  end
end
```

The plugin records active jobs and sampled wall time with `Ratomic::Map`, and
reports sustained contention after consecutive samples cross the configured
threshold. It does not change Sidekiq concurrency or sleep inside job
middleware. Dynamic tuning remains an application-level decision.

The probe is intentionally injected because GVL timing providers have different
APIs and availability across Ruby versions. Ratomic is the aggregation and
reporting layer, not the GVL instrumentation source.

## Development

After checking out the repo, run:

```bash
bin/setup
bundle exec rake
```

## Integration Testing

The default test suite does not require Redis. The Redis-backed Sidekiq
subprocess test is opt-in and uses the Redis service defined in `compose.yaml`:

```bash
docker compose up -d --wait redis
SIDEKIQ_RATOMIC_REDIS=1 \
  REDIS_URL=redis://127.0.0.1:6379/15 \
  bundle exec ruby -Itest test/integration/test_sidekiq_redis.rb
docker compose down
```

For a manual smoke test, see [`examples/README.md`](examples/README.md).

## Contributing

Bug reports and pull requests are welcome at
https://github.com/kanutocd/sidekiq-ratomic.

## License

The gem is available under the MIT License.
