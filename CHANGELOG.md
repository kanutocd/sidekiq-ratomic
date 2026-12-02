## [Unreleased]

- Add opt-in Sidekiq server middleware and lifecycle monitoring for sustained GVL contention.
- Aggregate sampled job metrics with Ratomic counters and maps.
- Document thread-level GVL scope, mixed CPU/I/O workloads, and Ractor limitations.
- Verify and document thread/Ractor sharing of the underlying `Ratomic::Map`.

