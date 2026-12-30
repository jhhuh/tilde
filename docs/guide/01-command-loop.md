# 1. What the loop can promise

Suppose you inherit a world with `Look :: Cmd String` and
`Take :: String -> Cmd ()`. You can run the operations. Now someone wants to
type them, recover after a mistake and inspect the same world that a program
is changing. Which parts of that request can a Haskell signature settle?

## The precise claim

For this **sequential, one-reply, pull-based loop**, the following arguments
suffice to construct a frontend. Read includes parsing. Print includes choosing
an output format. The endpoint can hide a local interpreter, a thread or an
ordinary application function.

```haskell
repl :: (Interp (Read i cmd) n, Interp (Print i cmd) n)
     => Endpoint s cmd n -> n ()

newtype Endpoint s cmd n = Endpoint
  { submit :: forall r. cmd r -> n (Either SubmitFailure r) }
```

The constraints imply `Monad n`. Input `i` is otherwise ambiguous, so the
terminal uses `repl @String ep`. This is a construction, with operational
assumptions. The signature alone supplies neither progress nor fidelity.
For a finite script assume each read eventually produces a verdict, each
accepted command returns a result or a termination signal, and each output
action completes. Also assume the parser, handler and renderer agree on the
meaning of a command, and no outside cancellation or bottom interrupts the run.

Under those assumptions the proof is by cases on one read, then induction on
the remaining reads. Inspect [runCommand and repl](../../src/Tilde/Loop.hs).

| Read | Submissions | Observable output | Next action |
|---|---:|---|---|
| `EOF` | 0 | none | stop |
| `QuitRead` | 0 | `Bye` | stop |
| `NoParse span` | 0 | `Unparsed span` | continue |
| `Parsed c`, success | 1 | `Answer` with the original command and reply | continue |
| `Parsed c`, command error | 1 | `Failed diagnostic` | continue |
| `Parsed c`, server exit | 1 | `Bye` | stop |

Thus one read can cause at most one submission. The endpoint implementation can
internally retry or duplicate effects. The proof says nothing about delivery at
that lower level. A blocking `getLine` also means server exit is only noticed
on the next submission. [LoopSpec](../../test/LoopSpec.hs) checks the cases,
including a command whose diagnostic literally says `server exited`.

## Why hide the reply type twice?

The parser discovers which command it has at runtime. It returns
`Some :: cmd r -> Some cmd`, hiding the particular `r`. Pattern matching brings
that index into scope. A rank-2 submitter accepts whichever index was hidden.
On success the loop constructs `Resp :: cmd r -> r -> Resp cmd`. The renderer
recovers the relationship by matching the command. It can print the actual
location for `Look` and the requested item for `Take`, whose reply is just `()`.
The index was fixed when the command was constructed. The evaluator supplies
a value of that type.

```text
raw chunks -> Read -> Some cmd -> submit -> Either SubmitFailure r
                  \                            /
                   +------ runCommand --------+
                              |
                   Response i (Resp cmd)
                              |
                          Print -> output
```

## Capabilities and identity

A client chooses the next command. An interpreter answers it. These roles are
relative to the interface. For instance the reader answers `Read` by requesting
`Raw` chunks. [Core](../../src/Tilde/Core.hs) gives two ways to talk about the
inner interface.

* `interp :: Interp cmd m => cmd r -> m r` uses the available instance.
  `run` folds a reified `Client cmd a` by repeatedly interpreting its steps.
* `submit ep` names a particular route and returns typed failures.
  `local` builds such a route from `Interp cmd m` and `Try m`. A remote or
  application-defined endpoint can implement the protocol directly.

An instance chooses code. A state runner or captured reference determines which
state the code touches. Reusing `local` in two separate `evalState` calls gives
independent counters in [CoreSpec](../../test/CoreSpec.hs). Sharing one runner in
the ticking world is an implementation decision that can be tested.

The theorem here is intentionally small. A GUI can consume a key event without
a `Read` instance. A script can discard responses. A total interpreter may never
need `Try`. [Chapter 7](07-critical-review.md) tests these boundaries.
[Next, wrap the world](02-wrapping-an-existing-dsl.md).
