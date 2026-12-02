# Sidekiq::Ratomic

Optional GVL contention monitoring for Sidekiq using Ratomic.

Sidekiq::Ratomic is an Ratomic-backed Sidekiq contention aggregation and
sustained-signal layer that can consume measurements from existing GVL
instrumentation providers.

## Installation

Requires Ruby `>= 4.0.0`, Sidekiq `>= 7.0`, and Ratomic `>= 0.4.3`.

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

The plugin records active jobs, finished/succeeded/failed job counts, and
sampled wall time with `Ratomic::Map`, then reports sustained contention after
consecutive samples cross the configured threshold. It does not change
Sidekiq concurrency or sleep inside job middleware. Dynamic tuning remains an
application-level decision.

This gem does not implement automatic concurrency tuning. It measures and
reports contention, but it does not dynamically resize processors or capsules,
pause job fetching, or choose concurrency bounds automatically.

The monitoring target is GVL contention among Ruby threads in a Sidekiq
process. It is useful for CPU-bound and mixed CPU/I/O workloads; I/O-heavy jobs
can also experience latency while reacquiring the GVL. It is not a Ractor-level
monitor: threads within one Ractor share that Ractor's GVL, while separate
Ractors can execute in parallel. Processes using multiple Ractors require a
Ractor-aware probe for meaningful per-Ractor measurements.

The probe is intentionally injected because GVL timing providers have different
APIs and availability across Ruby versions. Ratomic is the aggregation and
reporting layer, not the GVL instrumentation source. This lets the gem consume
measurements from an existing provider without making one instrumentation
implementation a mandatory dependency.

The repository includes Shopify's `gvltools` gem in its development `Gemfile`
so the optional provider can be exercised locally. Applications using the
published gem must add `gvltools` to their own bundle when using
`GvlToolsProbe`; it is not a runtime dependency of `sidekiq-ratomic`. The
optional `GvlToolsProbe` adapts Shopify's `gvltools` global wait timer and
requires an explicit `processor_count:` or Sidekiq `capsule:`. With a capsule,
the probe reads `capsule.concurrency`, keeping the contention denominator tied
to that capsule's configured processor count. `GvlTimingProbe` accepts
application-specific readers for other providers, and `GvlMetricsCallback`
aggregates callback payloads from gvl_metrics_middleware-like instrumentation.
These integrations are optional; the base gem does not require any of those
providers.

## Concurrent Metrics

This gem uses `Ratomic::Map` as its concurrent metrics store.
The test suite verifies that a map can be updated by multiple Ruby threads and
shared with a Ractor. The `Stats` wrapper adds a Ruby mutex for key tracking, so
the Ractor-shareability guarantee applies to `Ratomic::Map`, not automatically
to a `Sidekiq::Ratomic::Stats` instance.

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
