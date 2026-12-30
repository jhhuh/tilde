# 4. Cooperative scheduling and the Quake console

[Quake's host loop](https://github.com/id-Software/Quake/blob/master/WinQuake/host.c#L615-L639)
pumps input, executes buffered commands with `Cbuf_Execute` and later runs a
server frame. The pattern we borrow is **choosing a point in the frame where
commands may run**. The Haskell mailbox and typed replies are our own design.

## Two decisions

First choose the exposed vocabulary. A player may be allowed to request an
action, while a developer may directly edit velocities. Then choose *when* the
owner may act on it. These decisions are independent. A restricted command can
still violate an invariant if applied halfway through an update. For example,
a host could read the old velocity, accept a console edit, then overwrite it
using the stale value.

A sum `P :+: Q` lets a single program choose between vocabularies. It supplies
no policy for two clients competing to make the next change. For that we need
a scheduler. Consider three implementations.

## 1. Reify a host program

```haskell
data Yield r where Yield :: Yield ()

ticker :: Client (Cmd :+: Yield) ()
ticker = forever (send (InL Tick) >> send (InR Yield))
```

[QuakeSpec](../../test/QuakeSpec.hs) uses exactly this ticker. The recursive
interpreter in [Tilde.Quake](../../src/Tilde/Quake.hs) handles `InL` by evaluating
the operation. At `Yield` it drains a snapshot and checks a stop flag. The
state flows from one step into the next in one `evalStateT` call. Two
successive console ticks must fall in different batches because the second
is submitted after the first reply. At least one host tick separates them.
This gives a deterministic progress test without estimating elapsed time.

The [demo](../../app/Main.hs) adds a private `Pace` operation and sleeps 100 ms
between frames. That delay belongs to this program. The mailbox has no target
frame rate. A tight host loop can consume a full capability.

## 2. Use an existing callback

[Gloss](../../examples/App/Gloss.hs) already decides when to advance the world.
Its update function runs `tick <$> execStateT (drain mb) f`. A separate
terminal thread waits for replies. No syntax tree for the host is needed.

```text
terminal       enqueue A ------- wait ----- receive A ---- enqueue B
frame thread             snapshot [A] -> answer -> tick -> snapshot [B]
```

The consumer flushes a FIFO snapshot once per update. Arrivals after the
snapshot wait for the next update. A paused frame still drains. Moving the
pause guard outside `drain` would deadlock the very `resume` intended to
unfreeze the game. A snapshot limits the effect of continuous arrivals, but
its size and the cost of one command remain unbounded. An overloaded host
needs an admission limit and a per-frame budget.

## 3. Stay on the event thread

[Brick](../../examples/App/Brick.hs) delivers both committed lines and ticks
as events. Enter calls `runCommand local` and installs the returned state.
Waiting for a mailbox that only this handler could drain would deadlock.
The separate timer publishes to a bounded one-slot channel and drops excess
ticks. This is a policy for animation events. Dropping operator commands
would require a different contract.

These implementations order their own state updates. None makes a sequence
of separately submitted commands atomic. For an indivisible change, expose one
validated operation. [Next, examine interruption and recovery](05-recovery-and-lifetimes.md).
