# 3. The same REPL, real and abstract

*Code: `src/Repl/Read.hs`, `src/Repl/Print.hs`, `src/Repl/Pure.hs`, `src/Repl/IO.hs`,
`app/Main.hs`, `test/LoopSpec.hs`.*

`repl` and the DSL are fixed. What varies between a terminal and a test harness is
the instances for the outer alphabet, and nothing else.

## Reading is layered

R produces a *command*, not text — the Lisp division of labour: `read` yields a
datum, `eval` never sees characters. Under `Read` sits a primitive `Raw` that
yields one chunk of input with a prompt kind, and a `Parse i cmd` class whose
verdict on the accumulated chunks is `Incomplete | Invalid | QuitCmd | Complete`.
The `Read` instance is written once, generically, and loops on `Incomplete`:

```haskell
instance (Interp (Raw i) m, Parse i cmd) => Interp (Read i cmd) m
```

The buffer is local to one `Read`; the monad carries no reader state. Multiline
input therefore lives entirely inside R — adding it changed zero lines of
`repl`, E, P, or the Quake scheduler. `test/ReadSpec.hs` exercises it against a
list-backed `Raw`.

## Printing is symmetric

P receives a `Response i (Resp cmd)` and its `Render o cmd` instance chooses the
output alphabet and eliminates the existential response type. `Unparsed` carries
the whole failed span; `Failed` carries the server's error; `Bye` is a value, so a
test can assert on it.

## The two frontends

| | real (`Repl.IO`) | abstract (`Repl.Pure`) |
|---|---|---|
| monad | `IO`, or `StateT World IO` via lifting instances | `PureM i o st = StateT (Sess i o st) (Either Err)` |
| `Raw` | prompt, `hFlush`, `isEOF`, `getLine` | pop `inputs` |
| `Print` | `putStrLn . renderResponse . fmap render` | append `fmap render r` to `outputs` |
| `Try` | catch every synchronous exception, `displayException`; rethrow async | run the inner `Either`, restore state on `Left` |
| endpoint | `local` (standalone) or `withServer` (Quake) | `local` |

`runSession :: Proxy cmd -> st -> [i] -> ([Response i o], st)` is a whole REPL
session as a pure function. It is the test harness for everything in
`test/LoopSpec.hs` and `test/WorldSpec.hs`, and it is also the honest definition
of "abstract REPL": same loop, different partner on the outer interface.

## Running it

```
nix develop -c cabal run repl-theory -- standalone
```

runs frontend and server in one `StateT World IO`; the endpoint is `local`. The
lifting instances in `Repl.IO` (`Interp (Raw i) m => Interp (Raw i) (StateT s m)`
and likewise for `Print`, `Try`) are what let the frontend live in the server's
own stack. Chapter 4 runs the same `repl` against a server on another thread.
