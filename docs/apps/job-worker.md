# Work a SQLite queue

This worker counts the words in each queued message. How can an operator
retry a failed job and still tell how much work it took? Follow job 1
through a failure, a successful retry and a restart. The same SQLite row
holds the result and the attempt count.

![Retry a failed job and reopen the SQLite database](../demos/04-job-worker.svg)

[Watch with source and subtitles](../demos/index.html#04-job-worker) ·
[Terminal recording](../demos/04-job-worker.cast) · [All sessions](../demos/README.md)

A payload starting with the word `fail` deliberately fails on the first
attempt. This makes retry observable without an external service. Each
attempt saves its result and updates the job in one transaction.

```mermaid
flowchart LR
  T[console] --> L[MVar protecting connection and pause flag]
  P[500 ms worker] --> L
  L --> D[(SQLite jobs)]
```

Start with a fresh database and pause before adding jobs.

```sh
d=$(mktemp -d)
nix run .#job-worker -- "$d/queue"
```

```text
> pause
paused
> enqueue fail once
queued 1
> step
1 failed attempts=1 "fail once" => transient
> retry 1
ok
> step
1 done attempts=2 "fail once" => 2
> cancel 1
error: missing job or invalid transition
> enqueue discard
queued 2
> cancel 2
ok
> inspect 2
2 cancelled attempts=0 "discard" => -
```

Use `resume` to process the oldest queued job on each tick. Quit and launch
with the same path, then type `list`. Rows persist and the pause flag resets.

**Failure boundary.** Only failed jobs can be retried. Only queued jobs can be
cancelled. The SQL update checks the old state and the affected row count.
A failed attempt commits its diagnostic. A thrown transaction exception rolls
back that transaction. A pause or cancel request waits for ongoing database
work and cannot interrupt it. This single-process worker has no leases,
cross-process coordination or retry policy for a busy database. An email or
network call would need its own idempotency policy. See SQLite's
[transaction semantics](https://www.sqlite.org/lang_transaction.html).

[Implementation](../../examples/App/Jobs.hs) ·
[Transition and reopen tests](../../test/PracticalSpec.hs)
