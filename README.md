# REPL as a type

How much machinery does an application need to grow a console? Start with a
two-command console for a tiny world, then try eight integrations. Six reuse
a text dispatcher. Two games share a typed simulation and use different
strategies for scheduling commands.

## Quick start

With Nix flakes enabled, run this from the project root.

```sh
nix run . -- standalone
```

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

Now run `nix run .` and type `look` twice. Time advances between commands.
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

Both HTTP apps default to `127.0.0.1:3000`. Use separate ports to run them
together. The static server defaults to serving the working directory. Choose
a dedicated public directory. [Upstream versions, patches and licenses](upstream/README.md).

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
owns the integration dependencies. The package builds nine executables under
`result/bin`. `cabal test all` exercises the Haskell suite, including isolated
fixtures, real loopback clients and both game adapters without a display.
The flake also checks [rejected lifetime escapes](test/regions.sh) and verifies
the patches against locked tarballs. On Linux it drives the binaries, a real
terminal through a PTY, and a Gloss window under Xvfb. To replay that smoke test
after `nix build`, use `nix develop -c python3 test/smoke.py result/bin`.

The flake targets x86-64 and ARM64 Linux and Apple Silicon macOS.
The locked nixpkgs revision no longer supports Intel macOS.

These are executable studies. The polling intervals, queue sizes, rollback
rules and operator trust assumptions are deliberate simplifications. Historical
design documents under `docs/superpowers` and `artifacts` describe the earlier
prototype. The chapters above describe the current code.
