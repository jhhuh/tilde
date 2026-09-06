# Dev journal — REPL as a type

## 2026-09-05 — design session (no code yet)

Goal: find what structure on a monad is semantically enough to give an
existing, non-REPL-aware monadic DSL a REPL — real or abstract — including
a Quake-style console attached to a running program.

Path taken, with dead ends:

- Started from "REPL = server / DSL program = client" (Hancock–Setzer
  polarity). **Corrected by user**: the REPL is *also* a client; the
  interpreter is the unique server. X11 analogy: interpreter = X server,
  program and console = two X clients. Roles are per-interface.
- Considered a first-class `Server` coalgebra with phantom-tag identity.
  **Dropped**: user judged it not relevant to implementation; we make the
  server ambient via `class Interp cmd m` (transformer-style identity).
- Considered a standalone lens type `Repl i o cmd { parse, render }`.
  **Dropped**: parse moved into `Read i cmd`'s instance, render into
  `Print i o cmd`'s instance (Lisp division: read → datum, eval, print).
- Multiline input forced a `Raw` layer under `Read` with a
  `Incomplete | Invalid | Quit | Complete` parser verdict. Changed zero
  lines of the loop — evidence the R/E/P/L cut is right.
- User pointed out submitting to an *already running* server needs a
  method of a different kind: it crosses monads. First tried a class
  `Submit cmd n`. **Corrected by user**: a running server (think IO) is
  reached through a *value* — an endpoint — not a constraint on the
  caller's monad. Now `Endpoint cmd n` record; `local` (n = m) and `spawn`
  (mailbox, Quake) construct it. Several servers of one type = several
  endpoints; this also removed the instance-overlap wrinkle.
- User raised endpoint/server lifetime. Chose ST-style region tag on
  `Endpoint s cmd n` + bracketed `withServer` (endpoint ⊆ server ⊆ scope)
  over linear types (would need `linear-base`, awkward with IO/StateT).
  Residual runtime case: server exits early → `Left ServerExited`.

Result: spec at docs/superpowers/specs/2026-09-05-repl-theory-design.md.

## 2026-09-05 — implementation

Built per the plan in docs/superpowers/plans/2026-09-05-repl-theory.md.
Deviations from the spec, all recorded in the notes: `Endpoint.submit` is
rank-2 (`forall r. cmd r -> n (Either Err r)`) so `restrict` is a
one-liner; `Print i cmd` drops the phantom `o` (the `Render o cmd` instance
chooses it) to avoid ambiguous types in `repl`; reader constructors are
`NoParse`/`QuitRead`/`QuitCmd` to avoid clashing with `Response`.
`repl` needs `-XAllowAmbiguousTypes` and is called as `repl @String ep`.
Smoke logs: artifacts/logs/.

Two fixes in `Try IO` (`src/Repl/IO.hs`) beyond the spec: under GHC 9.10,
`E.displayException e` is what gives a clean inner message (no wrapping
noise) for the exception carried inside `SomeException`; and asynchronous
exceptions (`SomeAsyncException` — Ctrl-C, `ThreadKilled`) must be
recognised via `E.fromException` and rethrown rather than turned into
`Left`, or a failing command could swallow a user's interrupt. Wrapping
`Console` (`Example.Wrap`) needed a `Monad m` context added to
`instance (Monad m, Interp Cmd m) => Interp Console m` — `interp = interp
. inject` alone left `m` underconstrained. GHC actually used: 9.10.3 from
nixos-unstable (the plan's `flake.nix` sketch assumed 9.8.4; the shell
pins nothing and nixos-unstable had moved on). `Repl.IO`'s instances
(`Try IO`, `Interp (Raw String) IO`, the `StateT` lifting instances, etc.)
are orphans by design — that module is the chosen home for every IO-facing
instance, on purpose, so the DSL and pure code stay IO-free — and `-Wall`
currently reports them under `-Worphans` at build time; not silenced,
since there is nowhere better to put them.

## 2026-09-06 — review fixes

`withServer` now masks around the fork so the window between forking the
program and installing the callback's `finally` can't be interrupted, and
the post-callback join (stop flag + `takeMVar done`) runs under `restore`'s
`finally` so it happens even if the callback itself throws. Three
`QuakeSpec` tests added: a throwing callback still stops and joins the
server (and rethrows); a failing console command leaves the world
unchanged, observed through the console itself (rollback); and a submit
that races into the mailbox during the program's last frame is answered
with `serverExited` rather than stranded. `-Wno-orphans` added to
`Repl.IO` and `test/CoreSpec.hs`, each with the by-design rationale
inline. Suite is 35 tests.

## 2026-09-06 — final-review fixes

The region tag was on the handle, not the monad, so with `n = IO` it did not
bind: `withServer st prog (\ep -> pure (submit ep))` typechecked, because
`submit ep :: cmd r -> IO (Either Err r)` mentions no `s` and is an ordinary IO
function that can walk out of the scope. Fixed as `ST` does it — a tagged
`newtype Region s a = Region (IO a)`, exported abstractly, with the console's
`Raw` and `Print` capabilities lifted through it; the callback now has type
`forall s. Endpoint s cmd (Region s) -> Region s a`, so both the endpoint and
`submit ep` mention the skolem and neither can be named outside. Verified by
uncommenting the escape example: GHC rejects it with `Couldn't match type 's1'
with 's'`. `MonadFail` had to be derived alongside `MonadIO` (the tests use
failable `Right x <-` patterns, which `IO` supported).

`describe` now prints `moves`, so the QuakeSpec rollback test — which scrubs
only `t=` before comparing — actually compares the counter that `Take` bumps
before it fails. Without it the test could not have seen a kept effect.

`serverExited` now ends the loop with `Bye` instead of printing
`error: server exited` and carrying on; that matches spec §3.9 and was an
undeclared deviation. Covered by a new `LoopSpec` test with a dead endpoint,
which also checks the loop reads no further input.

The two `HasWorld` home instances moved from `Example.World` to `Example.Wrap`
(orphans there, with the rationale inline): saying where the world lives is the
wrapper's job, and `Example.World` now imports nothing from `Repl.*` but
`Repl.Core`. `Sess`'s field `world` renamed to `server` — it is the server's
state whatever the DSL is. `Parse String Console` got a `parse [] = Incomplete`
equation; `Read` never calls it with `[]`, but `Parse` is public. Suite is 36
tests.
