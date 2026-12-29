# 7. Critical review of the abstraction

The original proposal used an “if and only if” claim about monads that can host
a REPL. Its useful part is a recipe for writing one particular loop. A necessity
claim about *all* interactive applications needs a definition of observable
behaviour and a translation from each implementation. We have neither.
Here are concrete attempts to break the stronger claims.

## Are the constraints sufficient?

For constructing the term, yes. For the intended behaviour, consider two
endpoints for the same `cmd`.

```haskell
closed :: Endpoint () cmd IO
closed = Endpoint (\_ -> pure (Left ServerExited))

stuck :: Endpoint () cmd IO
stuck = Endpoint (\_ -> atomically retry)
```

Both typecheck with the imports from Core and STM. Neither offers a useful
interactive evaluator. The second can wait indefinitely or provoke deadlock
detection. Even a responsive handler can return stale state or silently ignore
an edit. The [case analysis](01-thesis.md) proves a property of the loop
conditional on the handlers. It gives no progress theorem for its environment.

## Are they necessary?

For an application with a handful of homogeneous commands, try this smaller
baseline. The surrounding UI decides when to call it and how to display errors.

```haskell
dispatch :: TVar Bool -> String -> IO String
dispatch flag line = case words line of
  ["status"] -> show <$> readTVarIO flag
  ["pause"]  -> atomically (writeTVar flag True)  >> pure "ok"
  ["resume"] -> atomically (writeTVar flag False) >> pure "ok"
  _          -> pure "unknown command"
```

There is no indexed result, `Try` instance, freer program or region. The UI
could just as well call a record of application operations. Six integrations
use a variant of this baseline plus [a shared adapter](../examples/App/Console.hs)
to reuse help, error layout and EOF handling. Brick goes further in a different
direction. It keeps the typed command path and bypasses both terminal
interpreters. Each is a counterexample to a different necessity claim.

## Which machinery earns its place?

| Device | Evidence for it | Cost or narrower alternative |
|---|---|---|
| Indexed GADT | World pairs a string query and a unit edit, Flight returns a structured state | For only textual replies, use an ordinary sum or dispatcher |
| Existential package | A heterogeneous FIFO preserves each request's exact reply slot | For one response type, `TQueue (Request, TMVar Reply)` suffices |
| Rank-2 `submit` | The caller selects the index separately on each invocation | A record with a field per operation avoids indexing |
| Rank-2 callback and nominal role | The GHC negative tests reject retagging a submission | IO endpoints can instead check closure dynamically |
| Freer `Client` | The ticking World scheduler inspects individual `Yield` steps | Gloss already has an update callback, Brick already serializes events |
| `Try` | `local` shares one translation of errors across World and Flight | A handler already returning `Either` can construct an endpoint directly |

## Can an ambient interpreter stand for a running server?

[CoreSpec](../test/CoreSpec.hs) uses one counter instance and even the *same*
local endpoint. It increments in one `evalState` run, reads 1 there, and
reads 0 in another. The typeclass selects the implementation of the operations.
Distinct invocations can still choose distinct state. Conversely, HTTP handlers
live in different computations and share a single reference. [HttpSpec](../test/HttpSpec.hs)
checks both sides of that positive case with parallel updates. In practice,
trace the allocation site and the runner that carries the reference.

## Where does recovery stop?

A parse error, domain rejection, host termination and cancellation have
different consequences. The first two generally permit another line. If an
in-flight caller sees `ServerExited` it lacks a definitive commit outcome.
[Cancelling a drain](../test/QuakeSpec.hs) releases waiters. [The external
write test](../test/IOSpec.hs) shows why recovery cannot imply compensation.
The session tests also show how changing transformer order changes visible
state. There is no universal rollback law for `Try`.

## Limits of the evidence

The experiments use one local operator, trusted commands, small snapshots
and bounded test workloads. Neither the region type nor `restrict` authenticates
a caller. Nested scopes do not automatically interoperate. A nominal tag
protects region actions but cannot make arbitrary IO resources safe. The
server still needs a stop policy and a join. A high-volume queue would also
need a capacity policy, cancellation semantics and latency measurements.

A reasonable conclusion is to reuse the smallest common component with an
observable benefit. The integration question becomes *where is there already
a safe place to call the API?* [Chapter 8](08-integration.md) answers that
question by following real call paths.
