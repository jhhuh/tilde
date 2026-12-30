# 9. Eight integrations side by side

The examples answer two different questions. How much code does the complete
example take? Which lines specifically connect the console to the host?
The smallest runnable example here is a server with a large existing dependency.
The largest includes most of an upstream tutorial. Module size alone would give
a misleading answer.

## Measured source budget

These are physical lines, including comments and blank lines. Each executable
also has a two-line entry point. Shared code and tests are counted separately.
For the four new services, the last column counts from the `command` signature
through `main` inclusive. This includes application-specific semantics such as
retry and validation along with wiring. For the games, the ranges include
input, scheduling and startup, excluding the drawing functions. The HTTP
entries measure actual upstream diffs.

| Application | Module | Lines | Console and host integration |
|---|---|---:|---|
| [Log](../apps/log-monitor.md) | [Log.hs](../../examples/App/Log.hs) | 65 | 24, lines 42–65 |
| [Jobs](../apps/job-worker.md) | [Jobs.hs](../../examples/App/Jobs.hs) | 80 | 36, lines 45–80 |
| [Directory](../apps/directory-watcher.md) | [Watch.hs](../../examples/App/Watch.hs) | 88 | 30, lines 59–88, plus the 54-line [nested shell](../../examples/App/Shell.hs) |
| [Configuration](../apps/config-service.md) | [Config.hs](../../examples/App/Config.hs) | 66 | 28, lines 39–66 |
| [Gloss](../apps/gloss-game.md) | [Gloss.hs](../../examples/App/Gloss.hs) | 83 | 19, lines 13–19 and 72–83 |
| [Brick](../apps/brick-game.md) | [Brick.hs](../../examples/App/Brick.hs) | 83 | 24, lines 23–39 and 77–83, plus widget setup |
| [Static](../apps/static-server.md) | [Static.hs](../../examples/App/Static.hs) | 45 | [41 additions and 2 deletions](../../upstream/wai-app-static.patch) |
| [Scotty](../apps/scotty-console.md) | [Scotty.hs](../../examples/App/Scotty.hs) | 105 | [32 additions and 5 deletions](../../upstream/scotty.patch) |

[Console.hs](../../examples/App/Console.hs) contributes 66 shared lines for the
six textual services, including helpers for arguments, bounded numeric input
and polling. [Flight.hs](../../examples/App/Flight.hs) contributes 135 shared
lines for both games. Its last 59 lines define edits, commands, parsing,
interpretation, rendering and submission of one line. The small frontend
ranges make sense only after paying that common cost.

```sh
nix develop -c wc -l examples/App/*.hs
git apply --numstat upstream/*.patch
```

The counts are an audit aid. These apps have different features and failure
policies. This sample cannot estimate a typical project's effort or prove a
speed advantage.

## Where the guarantee lives

| Application | Owner and ordering | Success means | Main limitation |
|---|---|---|---|
| Log | poll and console serialize on a cursor MVar | filter or pause affects later polls | byte offsets miss some rotations |
| Jobs | one protected connection and a transaction per operation | a row transition committed | no distributed claim or compensation |
| Directory | one locked snapshot per scan | a complete scan was published | changes between scans disappear |
| Configuration | candidate read outside STM, swap inside | next heartbeat can use the new pair | one volatile restore point |
| Gloss | one frame owner drains a FIFO snapshot | command evaluated at that boundary | a blocked frame delays every caller |
| Brick | key and timer events in one loop | reply and state installed together in the panel | long commands stall rendering |
| Static | admission transaction per request | subsequent admissions see a mode change | in-flight transfers continue |
| Scotty | route and console update one TVar | one atomic mutation | a later request may see intervening writes |

## Three comparisons worth reproducing

**Identical simulation, different ownership.** In [FlightSpec](../../test/FlightSpec.hs)
submit a velocity edit, ten steps and a query through Gloss's queue. Enter the
same lines as Brick key events. Both produce the same unrounded state. Now
pause the clock producer. Brick still dispatches Enter. A Gloss host that stops
calling its update function would stop answering. In the actual implementation
pause stops physics only. Determinism here concerns a fixed event sequence.

**Persistent failure and volatile recovery.** The worker commits a failed
attempt, then allows a retry that survives a restart. The configuration service
rejects the candidate before publishing and can restore a previous value only
until exit. Both print ordinary text. Reading the printed replies alone would
hide the most important difference. [PracticalSpec](../../test/PracticalSpec.hs)
reopens the database and inspects both configuration states.

**Hook and shared runner.** Static middleware sees requests without requiring
a route edit. Scotty needs the same state allocation as the handlers.
[HttpSpec](../../test/HttpSpec.hs) checks eight static clients plus two later
requests. The Scotty counter starts at 5, receives eight HTTP increments of 2,
eight console increments of 3 and one increment of 1. A final value of 46 is
independent of their order. Replacing addition with assignment would remove
that property.

The useful commonality across all eight is the boundary between selecting
an operation and observing its outcome. Persistence, progress and ownership
remain responsibilities of the host. [Next, decide what to adopt](10-guidelines.md).
