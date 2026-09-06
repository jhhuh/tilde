# 4. A console on a running program

*Code: `src/Repl/Quake.hs`, `app/Main.hs`, `test/QuakeSpec.hs`.*

## Fan-in is not free

A client can address many servers for nothing: interfaces have a coproduct, and a
`Client (P :+: Q)` just issues commands from either vocabulary. The other direction
has no canonical construction. Two clients of one server — here the running
program and the console — must be *interleaved*, and the free monad offers no
interleaving; something must choose whose command goes next. That something is a
scheduler, and the X server has the same job: it serializes requests from all
its clients.

## Two independent choices

"Console goes through the program" versus "console reaches the interpreter
directly" is one axis; "who decides when" is another:

| | timing: **program yields** (cooperative) | timing: **interpreter schedules** (preemptive at bind) |
|---|---|---|
| vocabulary: **program's own API** | Emacs, Lua-scripted applications | odd: an exposed API interrupted mid-invariant |
| vocabulary: **sub-interface of the interpreter** | **Quake** — cvars and game commands, drained at the frame boundary | debugger / `xdotool` — full power, no consistency guarantees |

Going through the program means the program must be a *server* of its exposed
API while remaining a client of the interpreter — a `[P, Q]`-coalgebra, which an
ordinary `Client P ()` is not. Reaching the interpreter directly leaves the
program untouched but puts the scheduling burden on the interpreter. Both pay for
fan-in; they pay in different places. Preemption at bind granularity is cheap
but lets the console change `A` between a program's `x <- readA` and
`writeB (f x)`.

Quake sits in the mixed cell: sub-interface vocabulary (the console bypasses the
game to reach engine state), program-chosen timing (the console is drained once
per frame, when the program's invariants hold). It is powerful *and* safe, and it
costs the program one line per frame. That is the cell implemented here.

## Yield

```haskell
data Yield r where Yield :: Yield ()
ticker :: Client (Cmd :+: Yield) ()
ticker = forever (send (InL Tick) >> send (InR Yield))
```

The program gains one summand and one command. This is the only edit to a
pre-existing program, and it is the only place anything transformer-like — a
coroutine's `yield` — appears in the design. It requires the program to be a
`Client`, i.e. to have kept its syntax (chapter 2).

## withServer

```haskell
withServer :: Interp cmd (StateT st IO)
           => st -> Client (cmd :+: Yield) ()
           -> (forall s. Endpoint s cmd (Region s) -> Region s a) -> IO a
```

`Region s` is IO with a tag; the console's `Raw` and `Print` instances lift
through it, so `repl` runs there unchanged.

`withServer` forks the program under its interpreter and hands the callback an
endpoint backed by a mailbox: `submit` enqueues the command with a reply slot and
blocks on the slot. The server's `Yield` handler drains the mailbox, runs each
command in the server's own monad under `try`, fills the slots, paces the frame,
and resumes the program. The interpreter is ambient in one `StateT World IO`, so
the program and every drained command provably touch the same state — and the
console reaches *that* server because it holds *that* endpoint. Server identity
is a runtime value, like an X client's display connection; two running servers
of the same `cmd` are two endpoints. The contract is cooperative: a program
with no `Yield` cannot be stopped.

`app/Main.hs` attaches the console with `repl @String (restrict inject ep)`: the
server runs the whole DSL, the console sees `look` and `take`. Type `look` twice
and `t=` has advanced — the world kept ticking while you typed.
