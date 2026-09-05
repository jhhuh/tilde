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
  method of a different kind: it crosses monads. Added **S** (`Submit`),
  a mailbox in the Quake case, collapsing to `try . interp` when frontend
  and server share a monad.

Result: spec at docs/superpowers/specs/2026-09-05-repl-theory-design.md.

Known wrinkle for the plan phase: the generic standalone instance
`instance (Interp cmd m, Try m) => Submit cmd m` overlaps with the
mailbox instance `Submit cmd IO`; resolve with a newtype for the mailbox
frontend or by making the standalone instance concrete per `m`.
