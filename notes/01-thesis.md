# 1. What a REPL is

*Code: `src/Repl/Core.hs`, `src/Repl/Loop.hs`.*

## The question

A monadic DSL exists. It was not written with a REPL in mind. What structure on a
monad is *semantically sufficient* to run (a subset of) that DSL as a REPL — a
real one on a terminal, or an abstract one (a pure trace, a test harness) — and,
Quake-console style, to do so while a program in the DSL is running?

## Interfaces, clients, servers

Vocabulary follows Hancock–Setzer (*Interactive programs in dependent type theory*)
and Niu–Spivak (*Polynomial Functors*).

- An **interface** is a family of commands indexed by their response type: a GADT
  `cmd :: Type -> Type`. As a polynomial functor, `P X = Σ (c : cmd r). (r → X)`:
  positions are commands, directions are responses.
- A **client** of an interface is a term of the free monad on it. It *chooses* a
  command and must accept any response. `Client cmd` in `Repl.Core` is the freer
  encoding; every `Step` is a place where control could pass elsewhere.
- A **server** accepts any command and *chooses* the response. Abstractly it is a
  coalgebra `νX. Π (c : cmd r). (r × X)`. Here servers are **ambient**: a
  typeclass `Interp cmd m` says "the monad we are in answers `cmd`". This is the
  same choice monad transformers make — the server is the base monad — and it buys
  the same thing: there is exactly one `m`, so everyone who interprets `cmd` in it
  reaches the same server. The cost is that the server is not a first-class,
  steppable value. Chapter 6 says what that would add.
- **Pairing** a client with the ambient server is a fold: `run`.

## Roles are per interface

Who is the server? The one who *answers*. Against the DSL's interface the
interpreter is the unique server, and both the DSL program and the REPL are
clients — they choose commands. This is the X11 topology: the interpreter is the
X server, the running program and the console are two X clients of one display.
"Server" has nothing to do with size or remoteness; it names a quantifier
polarity (`Π` then `Σ`) at one interface. One component usually plays both
roles against different interfaces: the REPL is a client of the DSL and a server
of the terminal.

## The REPL as a square

There are two alphabets, an outer one for the REPL and an inner one for the DSL,
each with a forward and a backward half:

```
        outer (REPL, monad n)          inner (DSL server, monad m)
forward    i      ── R ──▶  Some cmd  ── S ──▶  E: cmd ──▶ Resp cmd
backward   o      ◀── P ──  Response  ◀── S ──  (reply)
                      L: iterate, terminate            Try: recover
```

| capability | where | constraint | meaning |
|---|---|---|---|
| **R** Read   | `n` | `Interp (Read i cmd) n` | obtain a *command* (parsing included), or report EOF / unparsable input |
| **S** Submit | `n → m` | a value `Endpoint s cmd n` | hand a command to a running server and wait for its result or failure |
| **E** Eval   | `m` | `Interp cmd m` | the DSL's own interpreter, untouched |
| **Try**      | `m` | `Try m` | failure observable as a value, so the server answers `Failed` instead of dying |
| **P** Print  | `n` | `Interp (Print i cmd) n` | render a `Response` |
| **L** Loop   | `n` | `Monad n` | recursion; stop on `Bye` / `EOF` |

`Some cmd` and `Resp cmd` are the same existential at two moments — a command
before and after it is answered. The response type `r` is born in E, travels
inside `Resp`, and is eliminated only in P's `Render` instance; `repl` never
mentions it.

## Why S is a value, not a constraint

`interp :: cmd r -> m r` is a call from *inside* `m`. When the server is already
running — a program's `run` is mid-execution — the console is outside that
computation and needs a method that crosses monads. A constraint on `n` ("this
monad can submit somewhere") has the wrong shape: a running server is reached
through a *handle* (a socket, a channel, a display connection) that you obtain
by starting it and can hold several of. So:

```haskell
newtype Endpoint s cmd n = Endpoint { submit :: forall r. cmd r -> n (Either Err r) }
```

`Interp cmd m` and `Endpoint s cmd n` are the same natural transformation
`cmd ⇒ n` in two social positions: ambient ("the monad I am in can do this") and
first-class ("here is a thing that can do this"). `local` turns the former into
the latter when `n = m`; `withServer` (chapter 4) builds one for a server on
another thread. The tag `s` bounds the endpoint's lifetime (chapter 5).

## The answer

```haskell
repl :: (Interp (Read i cmd) n, Interp (Print i cmd) n) => Endpoint s cmd n -> n ()
```

A monad `n` hosts an automatic REPL frontend for `cmd` iff it interprets
`Read i cmd` and `Print i cmd` and holds an `Endpoint s cmd n`. A monad `m`
hosts a server iff it interprets `cmd` and exposes failure as a value; every
such `m` yields a `local` endpoint. R, E, P are interface constraints, S is a
value, Try is the one control constraint. `repl` is the only REPL-specific term
in the code, and it fits on one screen.
