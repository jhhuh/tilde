# Tilde

Tilde adds a command prompt to a running Haskell program.

Tilde started as an attempt to express each part of a read–eval–print
loop as a constraint on a monad. Two constraints appear in
[`repl`](src/Tilde/Loop.hs).

```haskell
repl :: forall i cmd n s. (Interp (Read i cmd) n, Interp (Print i cmd) n)
     => Endpoint s cmd n -> n ()
```

The console's monad `n` handles reading and printing. For evaluation,
the caller supplies an endpoint. The loop is ordinary recursion.

## Commands

In [`Tilde.Core`](src/Tilde/Core.hs), the result type of a command
`cmd r` is `r`. An interpreter produces that result in a monad `m`.

```haskell
class Monad m => Interp cmd m where
  interp :: cmd r -> m r
```

`Read i cmd` and `Print i cmd` are themselves command types. The console
can interpret both even when the application runs in a different monad.

Quake's console motivated the distinction between interpreting a command
and submitting it. Two games can use the same interpreter. An endpoint
can refer to one game's mailbox.

```haskell
newtype Endpoint s cmd n = Endpoint
  { submit :: forall r. cmd r -> n (Either SubmitFailure r) }
```

## One iteration

1. [`Read`](src/Tilde/Read.hs) collects chunks of type `i` using `Raw`.
   It calls `parse` after each chunk and reads again on `Incomplete`.
2. [`runCommand`](src/Tilde/Loop.hs) calls `submit ep c` for
   `Parsed (Some c)`. On success, `Resp c a` lets the renderer match
   on the command `c` to format its result `a`.
3. [`Print`](src/Tilde/Print.hs) receives the response. The loop continues
   after `Answer`, `Unparsed` or `Failed`. A quit request or `ServerExited`
   produces `Bye` and stops the loop. EOF at a fresh prompt stops silently.

The same loop runs in a [terminal](src/Tilde/IO.hs) or over a
[list of inputs](src/Tilde/Pure.hs). An editor can call `runLine` once
per submission. It treats incomplete input as `Unparsed`.

## Where commands run

- `fromHandler` runs a function under `try`. `local` is `fromHandler interp`.
  [`Tilde.Console`](src/Tilde/Console.hs) uses `fromHandler` to adapt a
  `[String] -> IO String` dispatcher.
- A [mailbox](src/Tilde/Mailbox.hs) endpoint waits for a reply or closure.
  The application calls `drain` to process the current queue in FIFO order
  in `StateT st IO`.
- [`withServer`](src/Tilde/Quake.hs) runs a `Client (cmd :+: Yield) ()` on
  a worker thread and drains the mailbox at each `Yield`. The callback
  receives an `Endpoint s cmd (Region s)` scoped to that run.

A `Client` represents a program as commands and continuations.
[`Tilde.Signal`](src/Tilde/Signal.hs) uses `Client Call` to suspend a
function call. The [signal queue](src/Tilde/Signal/Queue.hs) accepts a
`Client` as a reply, so the handler can suspend again.

## Build and test

```sh
nix build
nix flake check
```
