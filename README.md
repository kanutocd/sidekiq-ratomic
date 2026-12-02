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

## Contributing

Bug reports and pull requests are welcome at
https://github.com/kanutocd/sidekiq-ratomic.

## License

The gem is available under the MIT License.
