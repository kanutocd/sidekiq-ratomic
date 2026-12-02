## [Unreleased]

- Add opt-in Sidekiq server middleware and lifecycle monitoring for sustained GVL contention.
- Aggregate sampled job metrics with Ratomic counters and maps.
- Clarify the gem's role as an Ratomic-backed contention aggregation and sustained-signal layer that can consume existing GVL instrumentation providers.
- Add optional `gvltools`, generic timing-provider, and callback aggregation adapters without adding mandatory instrumentation dependencies.
- Require `GvlToolsProbe` to use an explicit processor count or Sidekiq capsule concurrency for accurate contention measurements.
- Harden monitor shutdown and distinguish finished, succeeded, failed, and sampled job metrics.
- Document thread-level GVL scope, mixed CPU/I/O workloads, and Ractor limitations.
- Verify and document thread/Ractor sharing of the underlying `Ratomic::Map`.

