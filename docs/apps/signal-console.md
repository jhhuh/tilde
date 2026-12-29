# A console inside a function call

Two workers calculate `10 + multiplier * steps`. What happens if the
operator handling A asks a follow-up question while B is waiting?
Watch the queue give B the next turn, then return to A for approval.

![Handle nested requests and compare the plain result](../demos/11-signal-console.svg)

[Watch with source and subtitles](../demos/index.html#11-signal-console) ·
[Terminal recording](../demos/11-signal-console.cast) · [All sessions](../demos/README.md)

Both use three steps. A's multiplier is two, B's is four. Each worker can
suspend at a named call and let the operator decide how to compute the result.

## Run the same calculation two ways

```sh
nix run .#signal-console -- plain
# (16.0,22.0)
nix run .#signal-console
```

The live version starts with two pending requests. Try this session.

```text
#1 A physics.impulse 3
#2 B physics.impulse 3
pending | next | run ID | apply ID INPUT | return ID OUTPUT | consult ID INPUT | help | :quit
> run 2
error: next request is #1
> consult 1 5
ok
> run 2
ok
> next
#3 A physics.impulse 5
> return 3 7.25
ok
> next
#4 A accept "7.25"
> return 4 7.25
error: invalid output
> return 4 True
ok
> next
finished
> :quit
bye
velocities (A,B) = (Right 17.25,Right 22.0)
```

B was already waiting when A asked again. B therefore runs first and computes
`10 + 4 * 3`. A takes the supplied impulse, asks for approval and adds ten.
Answering `False` would discard the proposal and give A its original 16.

| Command | Effect on the oldest outstanding request |
|---|---|
| `pending` | Show all outstanding requests immediately |
| `next` | Wait for a request or for all workers to finish |
| `run ID` | Apply the original function to its original input |
| `apply ID INPUT` | Run it on a replacement input |
| `return ID OUTPUT` | Supply the result directly, skipping the function |
| `consult ID INPUT` | Ask again with this input, then request approval |

Invalid input keeps the request pending. The text interface accepts one
Haskell `Read` token per value. The operator is trusted to choose sensible
values. EOF or `:quit` releases outstanding requests with `Left ServerExited`.
A final answer already delivered to a worker wins the race with shutdown.

## What gets erased

[App.Signal](../../examples/App/Signal.hs) has two independent choices.
A channel fixes the types it exposes. Its default method computes
`pure (f x)`. Only sites that opt in to `pause` need `Show` and `Read`.

```haskell
instance Channel "physics.impulse" Int Double where
  intercept = pause

instance Channel "physics.velocity" Double Double
```

The same host code runs with both declarations.

```haskell
velocity :: Probes m => Body -> m Double
velocity body = do
  delta <- around @"physics.impulse" (steps body) (\n -> impulse body { steps = n })
  around @"physics.velocity" delta (10 +)
```

The host chooses how an edited input rebuilds the original argument. Here
only the step count is public. The function retains the body's multiplier.
The second call adds ten without publishing anything or inspecting its input.

| Type chosen for `m` | Behavior |
|---|---|
| `Identity` | `runIdentity . velocity` is a pure calculation |
| `IO` | An ordinary worker gets the result directly in `IO` |
| `Client Call` | Each channel's instance decides whether to pause |

The empty `Probes Identity` and `Probes IO` instances bypass even enabled
channels. There is no per-call lookup of an enable flag. The executable
selects a specialization at startup. Its binary contains both modes.

The [inspection test](../../test/inspection/Signal.hs) uses
[inspection-testing](https://hackage-content.haskell.org/package/inspection-testing)
at `-O2` with the flake's GHC. It compares optimized Core for the pure and
IO calculations with their handwritten formulas. It also compares the live
version with a version omitting the silent site, and checks that the pure
specialization contains no `Client`, `Call` or type-class dictionaries.
These checks apply to these specializations and compiler settings. An
unspecialized caller may still pass dictionaries. Run `nix flake check -L`
to repeat the checks.

## Why the handler can ask again

```mermaid
sequenceDiagram
    participant A as Worker A
    participant Q as FIFO queue
    participant B as Worker B
    A->>Q: 1. impulse 3
    B->>Q: 2. impulse 3
    Q-->>A: consult 5
    A->>Q: 3. impulse 5
    Q-->>B: run original
    Q-->>A: return 7.25
    A->>Q: 4. accept 7.25
    Q-->>A: return True
```

A handler has type `a -> (a -> b) -> m b`. In a live session the console
sends a `Client Call b` back to the worker. The [queue](../../examples/App/Signal/Queue.hs)
keeps one typed STM reply slot per pending request. Increasing IDs order
publication and distinguish concurrent uses of the same symbol.

At `Step request resume`, the worker waits for one decision and then drives
`handler >>= resume`. A new `Step` joins the tail of the queue. A `Pure`
result continues the caller. The console stays available while the worker
waits. Cancellation removes the pending ID. A late reply cannot accidentally
answer a different call.

The original function stays pure and the surrounding calculation explicitly
chooses its effect. The example assumes finite display values and terminating
operator choices. Repeatedly choosing `consult` retains more continuations.
The number of waiting workers has no global bound. A synchronous request
made directly from the only console reader could still deadlock.

[SignalSpec](../../test/SignalSpec.hs) covers demand, nesting, cancellation,
shutdown, races, major collections and concurrent callers. The Linux
[smoke test](../../test/smoke.py) drives the packaged program through the
session above and closes stdin during a nested request.
