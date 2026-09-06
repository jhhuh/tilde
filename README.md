# REPL as a type

What does a monad need so that an existing, non-REPL-aware DSL can be run as a
REPL — on a terminal, as a pure test session, or as a Quake-style console
attached to a running program?

Answer, in one line: the frontend monad must interpret `Read i cmd` and
`Print i cmd` and hold an `Endpoint s cmd n`; the server monad must interpret
`cmd` and expose failure as a value. See `notes/`.

| | |
|---|---|
| `notes/01` … `06` | the argument, chapter by chapter, each citing the code that backs it |
| `src/Repl/*`      | Core, Read, Print, Loop, Pure, IO, Quake — ~340 lines |
| `src/Example/*`   | a toy DSL given as GADT + interpreter, and its console wrapper |
| `docs/superpowers/specs/` | the design spec |

```
nix develop -c cabal test                          # every claim in the notes that is checkable
nix develop -c cabal run repl-theory -- standalone # frontend and server in one monad
nix develop -c cabal run repl-theory               # the world ticks; the console attaches
```
