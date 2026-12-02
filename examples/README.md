# Manual Smoke Test

This example runs a real Sidekiq server with the Ratomic middleware and a
Redis-backed queue. Redis is provided by Docker Compose using
`redis:8-alpine`.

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
