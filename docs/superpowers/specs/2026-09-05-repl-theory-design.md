# REPL as a Type: what a monad needs for an automatic REPL

Date: 2026-09-05
Status: approved design, awaiting implementation plan

## 1. Question

Given a monadic DSL that was written without a REPL in mind, what structure
on a monad `m` is semantically sufficient to run (a subset of) that DSL as a
REPL — either a real terminal REPL, or an abstract one (a pure trace, a test
harness) — and, in the Quake-console style, to do so *while a program in the
DSL is running*?

The project is notes-first. Its output is a set of markdown chapters whose
claims are backed by small Haskell modules that typecheck and, for one
example, run.

## 2. Theoretical frame

Vocabulary follows Hancock–Setzer (*Interactive programs in dependent type
theory*) and Niu–Spivak (*Polynomial Functors*).

- An **interface** is a family of commands indexed by response type — a GADT
  `cmd :: Type -> Type`. It is a polynomial functor
  `P X = Σ (c : cmd r). (r → X)`.
- A **client** of an interface is a term of the free monad on it: it *chooses*
  commands and accepts any response.
- A **server** of an interface accepts any command and *chooses* the response.
  Abstractly a coalgebra `νX. Π (c : cmd r). (r × X)`; in this project the
  server is *ambient*, i.e. a typeclass instance on the base monad `m`
  (§3.2). Making the server ambient is the same choice monad transformers
  make; it buys identity of the server (there is exactly one `m`) at the cost
  of the server not being a first-class steppable value. We accept that cost.
- Role tags are per-interface. Against the DSL interface, the interpreter is
  the unique server; both the DSL program and the REPL are clients — exactly
  the X11 topology (interpreter = X server; program and console = two X
  clients).
- A **REPL** is a morphism between two interfaces: the outer alphabet
  `(i, o)` (input chunks, output values) and the inner alphabet
  `(cmd, Resp cmd)`. Forward on inputs (parse), backward on outputs (render).
  The loop is not part of the definition; it is what you get by iterating.

## 3. Core design

### 3.1 The capabilities: R, S, E, P, L

```
        outer (REPL, monad n)          inner (DSL server, monad m)
forward    i      ── R ──▶  Some cmd  ── S ──▶  E: cmd ──▶ Resp cmd
backward   o      ◀── P ──  Response  ◀── S ──  (reply)
                      L: iterate, terminate            Try: recover
```

The REPL frontend and the DSL server may run in different monads (`n`, `m`).
They meet at **S**: an **endpoint**, a first-class value through which a
command is handed to a server that is *already running*. When `n = m`
(standalone REPL, pure harness) the endpoint is `local`, i.e. E + Try.

| capability | where | constraint | meaning |
|---|---|---|---|
| **R** Read   | `n` | `Interp (Read i cmd) n` | obtain a *command* (parsing included) or report EOF / unparsable input |
| **S** Submit | `n → m` | a value `Endpoint s cmd n` | hand a command to the running server and wait for its result or failure |
| **E** Eval   | `m` | `Interp cmd m` | the DSL's interpreter, untouched |
| **Try**      | `m` | `Try m` | failure observable as a value, so the server answers `Failed` instead of dying |
| **P** Print  | `n` | `Interp (Print i o cmd) n` | render a `Response` to `o` |
| **L** Loop   | `n` | `Monad n` | recursion; stop on `Bye` / `EOF` |

R and P are `Interp` instances; S is not a constraint but a value, because a
running server is reached through a handle (a socket, a channel, a display
connection), and there may be several:

```haskell
newtype Endpoint s cmd n = Endpoint
  { submit :: Some cmd -> n (Either Err (Resp cmd)) }   -- the frontend wraps this into a Response
--               ^ s: region tag bounding the endpoint's lifetime (§3.9)

repl :: Interp (Read i cmd :+: Print i o cmd) n => Endpoint s cmd n -> n ()

-- standalone: the frontend *is* the server; no process, no lifetime, any s
local :: (Interp cmd m, Try m) => Endpoint s cmd m
local = Endpoint (\(Some c) -> try (Resp c <$> interp c))

-- Quake: run the program under its interpreter for the duration of a scope;
-- the endpoint is its mailbox and cannot escape the scope (§3.8, §3.9)
withServer :: Interp cmd (StateT st IO)
           => st -> Client (cmd :+: Yield) ()
           -> (forall s. Endpoint s cmd IO -> IO a) -> IO a
```

`Interp cmd m` and `Endpoint s cmd n` are the same natural transformation
`cmd ⇒ n` in two positions: *ambient* ("the monad I am in can do this") and
*first-class* ("here is a thing that can do this"). The design uses the
ambient form for the DSL's own interpreter and the first-class form for the
running server.

**Answer to §1:** a monad `n` hosts an automatic REPL frontend for `cmd` iff
it interprets `Read i cmd` and `Print i o cmd` and holds an `Endpoint s cmd n`;
a monad `m` hosts a server iff it interprets `cmd` and exposes failure as a
value, and every such `m` yields a `local` endpoint. R/E/P are interface
constraints; S is a value; Try is the one control constraint.

### 3.2 Types (module `Repl.Core`)

```haskell
-- clients: freer / operational monad over an interface
data Client cmd a = Pure a | forall r. Step (cmd r) (r -> Client cmd a)

-- servers: ambient, one instance per (cmd, m)
class Monad m => Interp cmd m where
  interp :: cmd r -> m r

run :: Interp cmd m => Client cmd a -> m a     -- pairing = fold

-- sums of interfaces, à la carte
data (f :+: g) r = InL (f r) | InR (g r)
instance (Interp f m, Interp g m) => Interp (f :+: g) m

-- existential packages: a command before / after it is answered
data Some cmd = forall r. Some (cmd r)
data Resp cmd = forall r. Resp (cmd r) r

-- failure as a value (L)
type Err = String
class Monad m => Try m where
  try :: m a -> m (Either Err a)
```

### 3.3 Reading (module `Repl.Read`)

Reading is layered. The primitive is one chunk of input; `Read` is derived
once, generically, by accumulating chunks until the parser is satisfied.
Multiline input therefore lives entirely inside R and is invisible to E, P,
L.

```haskell
data Raw i r where
  Raw :: PromptKind -> Raw i (Maybe i)        -- Nothing = EOF
data PromptKind = Fresh | Continue             -- "> " vs "... "

class Parse i cmd where
  parse :: [i] -> ParseResult cmd
data ParseResult cmd = Incomplete | Invalid | Quit | Complete (Some cmd)   -- Quit: e.g. ":quit"

data Read i cmd r where
  Read :: Read i cmd (ReadResult i cmd)
data ReadResult i cmd = EOF | Unparsed [i] | Quit | Parsed (Some cmd)

-- provided once; the accumulation buffer is local to one Read
instance (Interp (Raw i) m, Parse i cmd) => Interp (Read i cmd) m
```

### 3.4 Printing (module `Repl.Print`)

```haskell
data Print i o cmd r where
  Print :: Response i (Resp cmd) -> Print i o cmd ()
```

The instance renders; `o` is the output alphabet it renders to. Rendering is
the only place the existential `r` inside `Resp` is eliminated.

### 3.5 The loop (module `Repl.Loop`)

```haskell
data Response i a
  = Answer a          -- parsed, ran, rendered
  | Unparsed [i]      -- parse failed; loop continues
  | Failed Err        -- interp threw; loop continues
  | Bye               -- quit; loop ends
```

`repl` is roughly ten lines: `Read`; on `Parsed c` call `submit c` and wrap
the result as `Answer`/`Failed`; on `Unparsed`/`Quit` build the matching
`Response`; `Print` it; recurse unless `Bye` or `EOF`. Evaluation and
recovery happen on the server side of `submit`; `Unparsed` and `Bye` never
cross to the server. Quitting is a
`Response`, not an exception, so the abstract harness can assert on it.

### 3.6 Subset exposure

Exposing a subset `cmd'` of the DSL vocabulary is an inclusion
`inject :: cmd' r -> cmd r` and one instance:

```haskell
instance Interp cmd m => Interp cmd' m where interp = interp . inject
```

No transformer is involved.

### 3.7 Real vs abstract REPL

`repl` and the DSL are fixed; only the instances for `Raw i` and
`Print i o cmd` (and `Try`) vary:

- **real**: `m = IO` (or a stack over it). `Raw` reads stdin with the prompt;
  `Print` writes stdout; `Try` catches exceptions.
- **abstract**: `n = m = State ([i], [Response i o], World)`. `Raw` pops;
  `Print` pushes; `Try` via `Either`; the endpoint is `local`. A whole
  session is a pure function `[i] -> [Response i o]`, which is the test
  harness.

### 3.8 Quake: console while a program runs

Two clients (the program and the console) share one server (the ambient
interpreter). Fan-in of clients onto a server is *not* free: someone must
schedule. We use the cooperative model:

- The program is a `Client (cmd :+: Yield)`, where `data Yield r where
  Yield :: Yield ()`. The DSL author adds one `Yield` per tick/frame. This is
  the only edit to a pre-existing program, and it is the only place anything
  transformer-like (a coroutine) appears in the design.
- `withServer` forks the program under its interpreter and hands the
  callback an `Endpoint s cmd IO` backed by a **mailbox**: `submit` enqueues
  `Some cmd` together with a reply slot and blocks on the slot. The console
  frontend runs `repl` against that endpoint in `n = IO`, on its own thread,
  blocking on stdin.
- The server side interprets `Yield` by draining the mailbox:
  `drain :: m [Pending cmd]`; for each pending command it runs
  `try (Resp c <$> interp c)` and fills the reply slot, then resumes the
  program. `[]` means "nothing
  pending", distinct from the frontend's EOF.
- Because the interpreter is ambient in `m`, the program and every drained
  command provably reach the same state: there is one `m`. The frontend
  reaches *that* server because it holds *that* endpoint — server identity
  is a runtime value, like an X client's display connection. Two running
  servers of the same `cmd` are simply two endpoints.

The notes record the 2×2 that this choice sits in (vocabulary axis: program's
own API vs sub-interface of the interpreter; timing axis: program-chosen
yield vs interpreter-chosen preemption) and why the Quake cell —
sub-interface vocabulary, program-chosen timing — is the useful one. The
other cells are described, not implemented.

### 3.9 Lifetimes: endpoint vs. server

"Lifetime" here means the *extent over which an interpretation is in force*
— handler scope — not a runtime notion. A forked thread is one model; the
dynamic extent of `runStateT` in the pure harness is another, and a `local`
endpoint escaping it would be a server with no state behind it. The two
lifetimes must be kept in the relation *endpoint ⊆ server ⊆ scope*. `withServer` enforces it with the
`ST`/region pattern plus a bracket:

- **Endpoint outliving server — a type error.** The tag `s` is a skolem
  inside the callback, so an `Endpoint s cmd IO` cannot be returned, stored
  in an outer `IORef`, or captured by another thread's result.
- **Server outliving endpoint — impossible by construction.** When the
  callback returns or throws, `withServer` asks the program to stop at its
  next `Yield` and waits for it.
- **Server finishing before the frontend — runtime.** Program termination is
  not in the type; the mailbox records that the server has exited, `submit`
  returns `Left ServerExited`, and `repl` reports it and ends with `Bye`.

Linear types (`-XLinearTypes`) would strengthen "cannot outlive" to "must be
closed exactly once", which matters when endpoints are passed between
components. For a single console frontend the region is sufficient and avoids
`linear-base`; noted under further directions.

### 3.10 Recovery

A failing command must not kill the console. `Try m` observes failure as a
value; the loop reports `Failed` and continues. Whether a failed command's
partial state effects persist or roll back is decided by where `Either` sits
in `m` (`StateT s (Either e)` rolls back; `ExceptT e (State s)` keeps). The
notes state this and show both with the example DSL.

## 4. What the DSL is assumed to be

The DSL arrives as a vocabulary GADT `cmd r` and an interpreter
`instance Interp cmd m` (equivalently a function `cmd r -> m r`). Nothing
REPL-specific is required of it.

Chapter 2 of the notes covers DSLs given otherwise:

| given as | to obtain `cmd` + `Interp` | REPL loses |
|---|---|---|
| freer / operational | already there | nothing |
| mtl class `MonadWorld m` | mechanical reification: one constructor per method, `instance MonadWorld (Client Cmd)`; the existing concrete instance is `Interp` | nothing, but programs must be `m`-polymorphic to be stepped |
| concrete stack `StateT S IO` | no `cmd`; hand-written `[(String, World ())]` | stepping, hence the Quake cell |

## 5. Wrapper author's obligations

Given a DSL, making it REPL-able requires exactly:

1. `instance Parse i Cmd` — the parser (DSL-specific).
2. `instance Interp (Print i o Cmd) m` — the renderer (DSL-specific).
3. Optionally a sub-vocabulary `Cmd'` with `inject`.
4. For Quake: one `Yield` per tick in the program.

Everything else (`Read` instance, `repl`, `local`, `withServer`, mailbox,
scheduler, abstract harness) is provided once.

## 6. Notes structure

`notes/` one markdown file per chapter; each cites the module that backs it.

1. **Thesis** — interfaces, clients, servers, the R/S/E/P/L square, `ReplC`,
   `repl`, why S is a value (endpoint) rather than a constraint. Roles via X11.
2. **Wrapping an existing DSL** — the freer ⊃ mtl ⊃ concrete spectrum (§4).
3. **Real vs abstract** — same `repl`, different `Raw`/`Print`/`Try`
   instances; the pure harness.
4. **Quake** — fan-in asymmetry, the 2×2, `Yield`, the scheduler.
5. **Recovery and lifetimes** — `Try`, rollback vs keep; `withServer`'s
   region + bracket, and the one residual runtime case.
6. **Further directions** (one paragraph each, no code) — servers as
   state-threading coalgebras (vs. the running-process endpoint we use);
   `+`/`⊗`/`[P,Q]` composition; lifetimes × wiring: ambient `Interp` =
   one stack + path wiring (transformer stacks), region-tagged endpoints =
   tree lifetimes + free wiring, linear endpoints = arbitrary partial-order
   lifetimes + free wiring (Poly wiring diagrams), with session types as the
   next step (a linear endpoint carrying a protocol); stateful REPLs
   (bindings, history).

## 7. Code structure

Single cabal package `repl-theory`, GHC via nix flake, dependencies kept to
`base` and `mtl`.

```
src/Repl/Core.hs      Client, Interp, run, :+:, Some, Resp, Try, Response, Endpoint, local
src/Repl/Read.hs      Raw, PromptKind, Parse, ParseResult, Read, ReadResult, generic instance
src/Repl/Print.hs     Print
src/Repl/Loop.hs      repl
src/Repl/Quake.hs     Yield, Pending, withServer (region-tagged mailbox over TQueue/MVar, bracketed), Yield handler
src/Repl/IO.hs        real instances: Raw over stdin, Print over stdout, Try over exceptions
src/Repl/Pure.hs      abstract instances over State; runSession :: [i] -> [Response i o]
src/Example/World.hs  the toy DSL: Cmd (move/look/take/tick), Interp over StateT World
src/Example/Wrap.hs   Parse, Print instances; sub-vocabulary Console' (look/take)
app/Main.hs           real console over a ticking program (Quake cell)
test/Main.hs          pure-session assertions, including Unparsed/Failed/Bye and multiline
```

## 8. Verification

- `cabal build` — every snippet the notes cite compiles.
- `cabal test` — the pure session harness: a fixed `[i]` yields the expected
  `[Response i o]`, covering a multiline command, an unparsable line, a failing
  command that leaves the loop alive, and `:quit`.
- `cabal run` — the real console attaches to the ticking program; manual
  smoke test recorded in `artifacts/logs/`.

## 9. Out of scope

Server as state-threading coalgebra; linear-typed endpoints; `⊗` of
independent servers; stateful REPLs; preemptive or concurrent scheduling;
readline/editing niceties; a general-purpose library API.
