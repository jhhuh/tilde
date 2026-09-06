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

