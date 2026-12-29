# Tilde — In-process consoles for Haskell

In Quake, the [`~` key opens a console](https://cdn.cloudflare.steamstatic.com/steam/apps/2310/manuals/QUAKE%20Manual.pdf?t=1572894215#page=7)
inside the game. Tilde asks how little code it takes to give a running
Haskell program a prompt of its own.

The program chooses which commands to expose and [when to run them](notes/04-quake.md).
Start with a two-command world, then try eight integrations. Six share a text
dispatcher. The two games share a typed simulation and schedule commands
differently.

## Watch the console in action

[Scroll through all 11 illustrated sessions](docs/demos/README.md). Each
example introduces the app, the reason to add a console and the result to
watch for. The orange dot follows each subtitle through the Haskell code.

For playback controls, download the raw [offline player](docs/demos/index.html)
from GitHub and open it in a browser. That single HTML file includes the
recordings, the game video and the full Haskell modules.

### One lander, two ways to take commands

In [Gloss flight](docs/demos/index.html#07-gloss-game), the game window
and terminal play in sync. Watch the pilot pause over the pad, advance
220 frames and resume the descent. [Download the window recording](docs/demos/07-gloss-game.webm).

[![The Gloss game window, terminal commands and Haskell code through touchdown](docs/demos/07-gloss-game.svg)](docs/apps/gloss-game.md)

In [Brick](docs/apps/brick-game.md) the game and prompt share a terminal.
A blocking line reader would freeze the ship.

<details>
<summary>Watch the ship keep moving as the pilot types <code>pause</code></summary>

[![Brick keeps ticking while its console accepts a command. Follow the event loop, command submission, manual steps and landing check.](docs/demos/08-brick-game.svg)](docs/apps/brick-game.md)

</details>

Try [session 05](docs/demos/index.html#05-directory-watcher) to see one
console open another. Run `nix run .#directory-watcher -- .` in a terminal,
enter `:shell`, then type `pwd` and `exit`. The nested `watch$` prompt runs
real shell commands with your permissions. The watcher keeps polling.

For the captioned terminal-only tour, run `nix run .#demos`.
It takes 3 minutes 22 seconds. Press Space to pause or resume.

## Quick start

With Nix flakes enabled, try the World example directly from GitHub.

```sh
nix run github:jhhuh/tilde -- standalone
```

From a local checkout, `nix run . -- standalone` starts the same
`repl-theory` executable.

```text
> look
at (0,0) t=0 moves=0 here=["lamp"] bag=[]
> take sword
error: no sword here
> take lamp
took lamp
> :quit
bye
```

Now run `nix run github:jhhuh/tilde` (or `nix run .` locally) and type
`look` twice. Time advances between commands.
[World](src/Example/World.hs) provides the operations.
[Wrap](src/Example/Wrap.hs) exposes only `look` and `take`. The executable
chooses between `local` and a console attached to the ticking world.

## Architecture

```mermaid
flowchart LR
  T[stdin or script] --> R[Read and parse]
  R --> C[runCommand]
  B[Brick event] --> C
  C --> E{Endpoint}
  E --> L[local interpreter]
  E --> M[STM mailbox]
  E --> D[application dispatcher]
  M --> H[host drains at a safe point]
  H --> A[reply or typed failure]
  L --> A
  D --> A
  A --> P[render to terminal, widget or trace]
```

The loop needs a way to read, submit and print. The application decides which
state is shared, where a command may run, what failure means and when to stop.
See the [three branches in code](notes/08-integration.md).

## Example gallery

Each walkthrough includes setup, a diagram, a session, a failure to try and
the tests that exercise it. Commands run from the repository root. Text consoles
in the gallery accept `help` and `:quit`. Keep stdin open while using the servers.

| Try it | Explore |
|---|---|
| `nix run .#log-monitor -- example.log` | [Follow a growing file and filter new lines](docs/apps/log-monitor.md) |
| `nix run .#job-worker -- jobs.sqlite` | [Retry a failed SQLite job](docs/apps/job-worker.md) |
| `nix run .#directory-watcher -- .` | [Reconcile a changing directory](docs/apps/directory-watcher.md) |
| `nix run .#config-service -- service.conf` | [Validate and restore a live configuration](docs/apps/config-service.md) |
| `nix run .#gloss-game` | [Fly Relay 07 with a separate console](docs/apps/gloss-game.md) in a graphical desktop |
| `nix run .#brick-game` | [Fly in a terminal and press `:` to open the prompt](docs/apps/brick-game.md) |
| `nix run .#static-server -- -d docs -p 8080` | [Put warp-static into maintenance mode](docs/apps/static-server.md) |
| `nix run .#scotty-console -- 3000` | [Change a counter while serving requests](docs/apps/scotty-console.md) |

The two HTTP examples adapt [warp-static.hs from wai-app-static 3.1.9.1](https://hackage.haskell.org/package/wai-app-static-3.1.9.1/src/app/warp-static.hs)
and [globalstate.hs from Scotty 0.22](https://hackage.haskell.org/package/scotty-0.22/src/examples/globalstate.hs).
[Compare the patches and licenses](upstream/README.md).

Both servers default to `127.0.0.1:3000`. Use separate ports to run them
together. The static server defaults to serving the working directory. Choose
a dedicated public directory.

## Experiment · A handler that can pause again

Run `nix run .#signal-console` to intercept a pure calculation in two workers.
Try `consult 1 5` to make a handler emit a second request. The waiting peer
gets the next turn. An empty channel instance leaves a site silent, and
`nix run .#signal-console -- plain` evaluates the same calculation with every
site disabled. [Follow the queue and inspect the optimized code](docs/apps/signal-console.md).

## Reading paths

**Building a console?** Start with [02 · Wrap the API](notes/02-wrapping-an-existing-dsl.md)
and [03 · Run a script or a terminal](notes/03-real-and-abstract.md).
Pick a scheduling strategy in [04 · The Quake console](notes/04-quake.md),
then use [05 · Failure and lifetimes](notes/05-recovery-and-lifetimes.md)
and [08 · Integration patterns](notes/08-integration.md) to evaluate your host.

**Testing the thesis?** Read [01 · What the signature guarantees](notes/01-thesis.md),
[06 · Coalgebras and polynomial functors](notes/06-further-directions.md)
and [07 · Counterexamples](notes/07-critical-review.md). Both paths meet at
[09 · What the eight examples cost](notes/09-comparison.md) and
[10 · Design guidelines and open questions](notes/10-guidelines.md).

## Verification

```sh
nix build
nix flake check
nix develop -c cabal test all
```

The [locked flake](flake.nix) supplies GHC and dependencies. The public Cabal
library contains only the core and World. The internal `applications` library
owns the integration dependencies. The package builds ten executables under
`result/bin`. `cabal test all` exercises the Haskell suite, including isolated
fixtures, real loopback clients and both game adapters without a display.
The flake also checks [rejected lifetime escapes](test/regions.sh),
[erasure of disabled signals](test/inspection/Signal.hs) and the patches
against locked tarballs. On Linux it checks the offline player in Chromium
and drives the binaries through a PTY and a Gloss window under Xvfb.
To replay the application smoke test
after `nix build`, use `nix develop -c python3 test/smoke.py result/bin`.

The flake targets x86-64 and ARM64 Linux and Apple Silicon macOS.
The locked nixpkgs revision no longer supports Intel macOS.

These are executable studies. The polling intervals, queue sizes, rollback
rules and operator trust assumptions are deliberate simplifications. Historical
design documents under `docs/superpowers` and `artifacts` describe the earlier
prototype. The chapters above describe the current code.
