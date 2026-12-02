# Manual Smoke Test

`sidekiq-ratomic` is an Ratomic-backed Sidekiq contention aggregation and
sustained-signal layer that can consume measurements from existing GVL
instrumentation providers.

This example runs a real Sidekiq server with the Ratomic middleware and a
Redis-backed queue. Redis is provided by Docker Compose using
`redis:8-alpine`.

This is a monitoring smoke test only. `sidekiq-ratomic` does not implement
automatic concurrency tuning.

The demo models GVL contention among Sidekiq's Ruby worker threads. It is
relevant to CPU-bound and mixed CPU/I/O workloads, and I/O-heavy jobs can also
be affected when they reacquire the GVL. It does not measure contention between
Ractors; multi-Ractor applications need a Ractor-aware probe.

To see deterministic evidence for the monitor and middleware behavior without
Redis, run:

```bash
bundle exec ruby -Ilib ./examples/monitoring_demo.rb
```

The demo accepts knobs for the wait-counter deltas, competing thread count,
sample interval, contention threshold, debounce window count, job sample rate,
queue, and worker class. For example:

```bash
bundle exec ruby -Ilib ./examples/monitoring_demo.rb \
  --wait-deltas 0.2,0.2,0.8,0.8 \
  --threads 4 \
  --interval 1 \
  --threshold 0.1 \
  --windows 2 \
  --sample-rate 1.0 \
  --queue cpu \
  --worker CpuHeavyJob
```

Use `--help` to see all options. `--wait-deltas` values are synthetic input
for the demo; they make the contention calculation reproducible and are not a
replacement for a production GVL timing provider.

The demo can also use Shopify's optional `gvltools` provider. This repository
already includes `gvltools` in its development `Gemfile`; applications using
the published gem should add it to their own bundle when they want to use
`GvlToolsProbe`:

```bash
bundle exec ruby -Ilib ./examples/monitoring_demo.rb \
  --provider gvltools --threads 4 --threshold 0.1 --windows 1
```

The `gvltools` mode enables its global timer, uses the explicit `--threads`
value as the processor count, runs a small CPU workload, and feeds the
resulting cumulative nanosecond timer into `GvlToolsProbe`. In a Sidekiq server,
pass the capsule instead so the probe reads that capsule's configured
concurrency. Provider instrumentation has runtime overhead; use it on an
appropriately scoped process and measure that overhead for your workload.

The output demonstrates middleware registration, job execution, contention
calculation from known wait-time counters and thread count, one callback after
sustained contention, and Ratomic-backed job, queue, worker, and GVL metrics.
Job metrics distinguish `jobs.finished`, `jobs.succeeded`, and `jobs.failed`;
the older `jobs.completed` counter remains a successful-job compatibility alias.
The Redis subprocess test below separately demonstrates a real Sidekiq process
fetching and executing a job through the installed middleware.

The metric store uses `Ratomic::Map`. Thread and Ractor shareability checks for
the map are covered by the regular test suite; the Ruby `Stats` wrapper itself
is not claimed to be Ractor-shareable because it uses a Ruby mutex for
metric-key bookkeeping.

Start Redis:

```bash
docker compose up -d --wait redis
```

Run the worker in one terminal:

```bash
REDIS_URL=redis://127.0.0.1:6379/15 bundle exec sidekiq -r ./examples/sidekiq_app.rb -q default -c 1
```

In another terminal, enqueue the smoke job:

```bash
REDIS_URL=redis://127.0.0.1:6379/15 bundle exec ruby -Ilib ./examples/enqueue.rb
```

The job writes `done` to `/tmp/sidekiq-ratomic-smoke` after Sidekiq executes
it. Remove that marker before repeating the test.

Stop Redis when finished:

```bash
docker compose down
```

The Redis subprocess integration test is opt-in:

```bash
SIDEKIQ_RATOMIC_REDIS=1 REDIS_URL=redis://127.0.0.1:6379/15 bundle exec ruby -Itest test/integration/test_sidekiq_redis.rb
```
