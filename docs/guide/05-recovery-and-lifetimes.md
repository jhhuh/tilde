# 5. Failure, recovery, concurrency and lifetimes

There are two separate questions. What can the caller learn? What has the
application already done? Returning an error settles only the first.

## Outcomes at the boundary

| Event | What the caller sees | What might already have happened |
|---|---|---|
| Invalid syntax | `Unparsed` | input has been consumed |
| Command rejection | `Left (CommandError message)`, then `Failed` | interpreter-dependent effects |
| Server gone | `Left ServerExited`, then `Bye` | a command may have committed without publishing its reply |
| Caller cancelled | exception leaves the wait | an enqueued command can still execute |
| Owner cancelled while draining | mailbox closes, unpublished replies observe termination | earlier replies and external writes can survive |

[LoopSpec](../../test/LoopSpec.hs) deliberately uses `"server exited"` as an
ordinary command diagnostic. Constructor matching keeps the session alive.
The public loop compresses quit and termination into `Bye`. A frontend needing
the distinction can inspect `submit` directly.

[Try IO](../../src/Tilde/IO.hs) rethrows exceptions in the `SomeAsyncException`
hierarchy. It converts other caught exceptions to diagnostic strings. This
classifies by exception type. Haskell also permits `throwTo` with other types.
An unevaluated result can raise later during rendering, outside this handler.
The policy is broad enough to hide programming errors. For sensitive work,
catch expected domain failures and evaluate replies to the required depth
inside the handler.

## A failed attempt in three stacks

`Take "sword"` increments `moves` before detecting the missing item.

| Stack | What the handler can recover | Moves afterwards |
|---|---|---:|
| `StateT s (Either e)` in `PureM` | initial state on `Left` | 0 |
| `StateT s IO` in `Tilde.IO` | initial value on caught failure | 0 |
| `ExceptT e (State s)` in `KeepM` | final state including the failed attempt | 1 |

[WorldSpec](../../test/WorldSpec.hs) compares the two pure stacks.
[IOSpec](../../test/IOSpec.hs) changes both a state value and an `IORef` before
throwing. Only the value rolls back. The job worker uses a SQLite transaction.
It intentionally commits a failed attempt so a later operator can retry it.
An operator retry after a lost reply needs an idempotency key or reconciliation
if repeating the operation would be harmful.

## Why the mailbox observes liveness

[Tilde.Mailbox](../../src/Tilde/Mailbox.hs) makes the following protocol explicit.

1. In one STM transaction, check liveness, allocate a typed `TMVar` and enqueue
   the command with that slot. If already closed, return an immediate failure.
2. Commit. In a **second** transaction, try reading the reply `orElse` waiting
   for liveness to become false. Waiting inside the enqueue transaction would
   hide the very command needed to produce a reply.
3. The single consumer takes a FIFO snapshot. It runs each command under
   `local` and publishes each completed result. Closure marks the mailbox dead
   and releases queued work. A fatal interruption of `drain` also closes it.

A finalizer that only flushes queued requests misses the command currently
running and the rest of a detached batch. All those callers can observe the
same live flag. A published reply wins when both branches are ready.
[QuakeSpec](../../test/QuakeSpec.hs) uses a barrier inside an operation, queues
more work, interrupts the consumer and checks all positions. This protocol
does not bound the wait on a live, stalled server. It assumes one owner,
which closes the mailbox at the end of its loop. See Harris et al.,
[Composable Memory Transactions](https://www.microsoft.com/en-us/research/publication/composable-memory-transactions/).

## The lifetime argument has two halves

```haskell
type role Region nominal representational

withServer :: Interp cmd (StateT st IO)
           => st -> Client (cmd :+: Yield) ()
           -> (forall s. Endpoint s cmd (Region s) -> Region s a) -> IO a
```

**Static scope.** The callback must work for a fresh `s`. Its result type `a`
is chosen outside that quantifier. The private constructor and runner keep
clients from extracting `IO`. A phantom role would still allow `coerce` to
retag an action for execution in a later callback. The nominal role closes
that route. [Retag](../../test/compile-fail/Retag.hs) and
[Store](../../test/compile-fail/Store.hs) test a returned action and storage in
a preexisting reference. [The check](../../test/regions.sh) first compiles both
against a temporary copy with just the role annotation removed. This control
rules out incidental failures such as a missing instance. See the
[GHC role rules](https://ghc.gitlab.haskell.org/ghc/doc/users_guide/exts/roles.html)
and Launchbury and Peyton Jones on [state threads](https://www.microsoft.com/en-us/research/publication/lazy-functional-state-threads/).

A client can still package a region action existentially. It lacks a matching
runner once the scope ends. `liftIO` can leak other references and spawn
threads. The raw `withMailbox` adapter deliberately exposes ordinary IO handles
with a runtime closed state. The phantom tag on `Endpoint` alone cannot enforce
any of these properties.

**Dynamic lifetime.** [withServer](../../src/Tilde/Quake.hs) installs cleanup
under a mask, runs the host unmasked and signals completion in a finalizer.
On callback return or exception it requests a stop at `Yield`, waits up to
one second for cooperation, then requests thread cancellation and waits for
cleanup. `withServerGrace` accepts microseconds. Use a threaded runtime for
the timer. The shutdown section defers interruption of the joining thread.
The grace period bounds the cooperative wait only. A masked host, a blocking
foreign call, a computation without interruptible points, or a stuck finalizer
can prevent return indefinitely. Early program completion also remains
possible. A validly scoped submission can therefore report `ServerExited`.

## Nesting

Inside `Region outer`, `liftIO` can start another `withServer`. Its callback
runs in `Region inner`. An outer submission has the wrong monad there.
Lexical nesting establishes an order of cleanup but supplies no general bridge
between the two regions. Collect a value before entering, return a result to
the outer scope, or explicitly design a supervisor with a shared protocol.
Even a suitable bridge would need a policy for cycles of synchronous waits.

[Next, compare these choices to mathematical models](06-coalgebras-and-composition.md).
