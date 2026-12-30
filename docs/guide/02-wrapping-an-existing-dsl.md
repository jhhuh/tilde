# 2. Wrapping an existing DSL or application

[World](../../src/Tilde/Example/World.hs) knows how to walk and pick things up.
[Wrap](../../src/Tilde/Example/Wrap.hs) knows what a person at the terminal may ask it
to do. Keeping these files separate makes it easy to identify the cost of
adding a console.

## Start with a vocabulary

```haskell
data Cmd r where
  Move :: Dir -> Cmd ()
  Look :: Cmd String
  Take :: String -> Cmd ()
  Tick :: Cmd Int
```

The instance `HasWorld m => Interp Cmd m` needs access to the world and a way
to fail. The wrapper supplies those operations for `PureM` and `StateT World IO`.
This is a particularly friendly starting point. Other applications expose less
syntax.

| Starting point | What to add | What can be stepped |
|---|---|---|
| Existing `Client Cmd` and interpreter | choose public constructors | each exposed `Step` |
| Class of first-order operations | a constructor per operation and an instance mapping methods to `send` | programs that can instantiate at `Client Cmd` |
| Concrete functions over `StateT S IO` | wrap selected calls or use a dispatcher | internal steps stay opaque, existing callbacks remain available |

For example, a small class can be reified as follows. Here `Cmd` is the
vocabulary above.

```haskell
class Monad m => MonadWorld m where
  look :: m String
  takeItem :: String -> m ()

instance MonadWorld (Client Cmd) where
  look = send Look
  takeItem = send . Take
```

A polymorphic program can instantiate at this instance when its other constraints
permit. An operation that takes a computation as an argument, such as a scoped
exception handler, would require more thought. A concrete action has no generic
operation to recover its original command syntax.

## Expose a subset

```haskell
data Console r where
  CLook :: Console String
  CTake :: String -> Console ()

inject :: Console r -> Cmd r
inject CLook = Look
inject (CTake it) = Take it
```

The inclusion preserves the reply type. The standalone interpreter delegates
with `interp = interp . inject`. An attached console uses `restrict inject ep`
on a full World endpoint. The paced executable adds another injection, `InL`,
to skip its private pacing commands.

The wrapper recognizes `look` and `take ITEM` and decides when a backslash needs
another line. The renderer turns a successful `CTake` into an acknowledgement
using the item carried by the command. [WorldSpec](../../test/WorldSpec.hs)
checks that typing `move N` produces `Unparsed`. The narrower endpoint also
prevents a Haskell caller from submitting `Move` through that route.

## When the application already has an API

Work backwards from a useful operation. Scotty's `modify` already updates a
`TVar` through `ReaderT`. Its console parses `add 3` and invokes `modify` under
the runner used by requests. Retrying a word-count job instead requires a
conditional SQL update inside a transaction. Both can share a boundary.

```haskell
type Dispatch = [String] -> IO String
data Line r where
  Line :: [String] -> Line String
```

[App.Console](../../examples/App/Console.hs) supplies this one-constructor adapter,
adds `help` and `:quit` and translates exceptions through `Try IO`. Its generic
parser recognizes nonempty input, so unknown commands are handler failures.
A text dispatcher leaves arity, validation and output format to the handler.
`words` discards runs of whitespace and offers no quoting.

[Flight](../../examples/App/Flight.hs) has `Status :: FlightCmd Flight` and
`Change :: Edit -> FlightCmd ()`. The typed status lets a headless test compare
complete simulation states without parsing rounded HUD text. This is a concrete
reason to carry the index through a queue.

## Exercise

Add a read-only command for the contents of the bag. Decide whether to expose
an existing query or add a new DSL operation. Check the pure trace, then run it
against the ticking world. A caller retaining the original `Cmd` handle still
has full access. Restriction attenuates one route and supplies no process-wide
access control.

[Next, run both interpretations](03-terminals-and-scripts.md).
