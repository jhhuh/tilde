# 5. Recovery, and who outlives whom

*Code: `Try` instances in `src/Repl/Pure.hs`, `src/Repl/IO.hs`; `KeepM` in
`test/WorldSpec.hs`; `withServer` in `src/Repl/Quake.hs`.*

## A failing command must not kill the console

`Try m` makes failure a value. `local` and the Quake `drain` both run
`try (interp c)`, so the frontend receives `Left e` and prints `Failed e`, and
the loop continues. `Unparsed` and `Bye` never cross to the server; they are
frontend verdicts.

## Rollback or keep is a choice of stack

Whether a failed command's partial effects persist is decided by where `Either`
sits relative to the state:

| stack | `try` | on failure |
|---|---|---|
| `StateT s (Either e)` — `PureM` | run the inner `Either`, restore `s` on `Left` | **rollback** |
| `StateT s IO` with exceptions — `Repl.IO` | catch every synchronous exception, unwrap to the inner message, rethrow async; restore `s` on `Left` | **rollback** (state is a value) |
| `ExceptT e (State s)` — `KeepM` in the tests | `lift . runExceptT` | **keep**: `s` has already moved on |

`Take "sword"` increments `moves` before discovering there is no sword.
`test/WorldSpec.hs` shows `moves == 0` afterwards under `PureM` and `moves == 1`
under `KeepM`, with the same interpreter and the same failure message. The DSL
did not choose; the monad did.

## Lifetimes are handler scopes

An endpoint is a handle to a server, and "lifetime" here means the *extent over
which an interpretation is in force* — handler scope — not a runtime notion. A
forked thread is one model; the dynamic extent of `runStateT` in the pure
harness is another, and a `local` endpoint escaping it would be a server with no
state behind it. The required relation is *endpoint ⊆ server ⊆ scope*.

`withServer` enforces it with the `ST`/region pattern plus a bracket:

- **Endpoint outliving server — a type error.** The callback runs in `Region s`
  with `s` a skolem, and `Region s` has no exit except `withServer` itself. So
  neither `ep` nor `submit ep :: cmd r -> Region s (Either Err r)` can be
  returned (the callback's result type may not mention `s`) or stored in
  anything created outside the scope. Putting the tag on the *monad* is what
  `runST` does too; a tag on the handle alone would let `submit ep`, an ordinary
  IO function, walk out.
- **Server outliving endpoint — impossible by construction.** When the callback
  returns or throws, `withServer` sets a stop flag, the program halts at its next
  `Yield`, and `withServer` waits for it.
- **Server finishing before the frontend — runtime.** Program termination is not
  in the type. The mailbox marks itself dead, drains and answers anything that
  raced in with `Left serverExited`, and later submissions get the same. `repl`
  answers `Bye` and stops; `test/QuakeSpec.hs` covers both
  paths: a submit after the program has exited, and a submit that raced into
  the mailbox during the program's last frame.

Regions make scopes *nest*: nested `withServer`s are a stack of servers, each
alive strictly inside the one below — the same shape as a transformer stack, for
the same reason. Chapter 6 says what linear types would relax.
