# 2. Wrapping a DSL that was not written for this

*Code: `src/Example/World.hs`, `src/Example/Wrap.hs`, `test/WorldSpec.hs`.*

## What the machinery assumes the DSL is

Two things, and nothing REPL-specific:

```haskell
data Cmd r where            -- (a) the vocabulary
  Move :: Dir -> Cmd ()
  Look :: Cmd String
  Take :: String -> Cmd ()
  Tick :: Cmd Int

instance HasWorld m => Interp Cmd m where ...   -- (b) the interpreter
```

`Example.World` is exactly this. `HasWorld` is the interpreter's own statement
of what it needs from a monad (state access and a way to fail); the REPL never
sees it.

## The spectrum: how much of the syntax the encoding preserves

"Free monad over the vocabulary" is not a claim about how a DSL was built; it is
the *universal* type of programs over that vocabulary, and every other monad
supporting the operations is an interpretation of it. The question for a REPL is
how much of that syntax the given encoding lets it observe.

| DSL given as | to obtain (a) + (b) | the REPL loses |
|---|---|---|
| freer / operational (GADT + interpreter) | already there | nothing |
| mtl class `class Monad m => MonadWorld m` | write one constructor per method; `instance MonadWorld (Client Cmd)` makes existing *polymorphic* programs into `Client Cmd` terms; the existing concrete instance is `Interp` | nothing, but the reification is by hand, and programs must be `m`-polymorphic to be stepped |
| concrete stack `type World = StateT S IO`, operations as functions | no `Cmd` exists; the best available vocabulary is a hand list `[(String, World ())]` | stepping — so no `Yield`, so no Quake cell; only the plain REPL |

The mtl reification is mechanical:

```haskell
class Monad m => MonadWorld m where
  look :: m String
  take :: String -> m ()

data Cmd r where Look :: Cmd String; Take :: String -> Cmd ()

instance MonadWorld (Client Cmd) where
  look = send Look
  take = send . Take
```

Any `forall m. MonadWorld m => m a` instantiates at `Client Cmd` and becomes a
steppable program. A value already at type `StateT S IO a` has been interpreted;
two syntactically different programs with the same behaviour are the same value,
and nothing can recover the steps.

## Exposing a subset

`Example.Wrap` exposes `look` and `take` at the console and hides `Move` and
`Tick`. A sub-vocabulary is a GADT with an inclusion:

```haskell
data Console r where CLook :: Console String; CTake :: String -> Console ()
inject :: Console r -> Cmd r
```

It can be exposed on either side of S, and both are one line:

- **server side** — `instance (Monad m, Interp Cmd m) => Interp Console m where interp = interp . inject`:
  wherever the full DSL is interpreted, the subset is too. Used by the standalone REPL.
- **endpoint side** — `restrict inject ep`: a handle to a full-`Cmd` server becomes a
  handle to a `Console` server. Used by the Quake console, whose server runs the whole DSL.

No transformer is involved in exposure. `test/WorldSpec.hs` checks that `move N`
typed at the console is `Unparsed`: the vocabulary boundary is the parser's.

## The wrapper author's whole job

1. `instance Parse String Console` — the parser, including the multiline rule.
2. `instance Render String Console` — the renderer.
3. `inject`, and one of the two exposure lines above.
4. For the Quake console only: one `Yield` per frame in the program (chapter 4).
5. The two `HasWorld` instances that give the world a home (`PureM`,
   `StateT World IO`) — the DSL states what it needs, the wrapper says where it
   lives.

`Example.World` is untouched.
