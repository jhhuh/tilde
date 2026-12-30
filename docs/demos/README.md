# Tilde · Terminal sessions

Scroll through eleven recordings below. Each starts with the app, the
motivation for a console and a result you can see in the recording.
The **Main app** and **Console** excerpts stay open alongside the supporting
code. The orange dot marks the excerpt each subtitle describes.

In [Gloss flight](index.html#07-gloss-game), the game window and its
terminal share the same playback controls. **Save window video** downloads
the [original WebM capture](07-gloss-game.webm). The following session shows
the same flight simulation with the game and console together in Brick.

For playback controls, open the [offline player](index.html) in a browser.
On GitHub, download the raw HTML file first. It includes all eleven sessions.
Scroll to a session or jump to it from the menu. Each recording remembers its
position while the page is open. **Play all** advances through the series
automatically. Select any filename to open the full Haskell module offline.
**Save .cast** downloads the recording for that session. Links to the original
applications open their versioned sources online. The **Upstream licenses**
link in the footer opens both notices offline.

<!-- BEGIN sessions -->

## 01 · Should a failed command cost a turn?

A small text adventure keeps track of nearby items, the player’s bag and a move counter.

**Motivation** · Picking up an item costs a move. What if the game counts the move before it discovers the sword is missing?

**Why it matters** · The state handler rolls back the failed turn. The counter stays at zero until the player takes the lamp.

![Standalone world with synchronized Haskell excerpts](01-standalone.svg)

[Implementation](../../src/Tilde/Example/World.hs) · [Open in player](index.html#01-standalone) · [Terminal recording](01-standalone.cast)

## 02 · Keep the world ticking while you type

The same adventure now has a clock. A worker thread advances it between player actions.

**Motivation** · A player can leave a command unfinished for seconds. Waiting for the next line would freeze the game.

**Why it matters** · The worker checks its mailbox between ticks. Compare the clock before and after the two-line command.

Inspiration · [Quake’s host loop](https://github.com/id-Software/Quake/blob/master/WinQuake/host.c#L615-L639)

![Ticking world with synchronized Haskell excerpts](02-ticking.svg)

[Implementation](../../app/Main.hs) · [Open in player](index.html#02-ticking) · [Terminal recording](02-ticking.cast)

## 03 · Pause a log reader without losing your place

A monitor follows a growing file, counts complete lines and keeps the last 20 matches.

**Motivation** · An operator needs to inspect errors while the service keeps writing. Where should reading resume?

**Why it matters** · The reader remembers its position in the file. Both new lines count, but only the disk error matches.

![Live log monitor with synchronized Haskell excerpts](03-log-monitor.svg)

[Walkthrough](../apps/log-monitor.md) · [Open in player](index.html#03-log-monitor) · [Terminal recording](03-log-monitor.cast)

## 04 · Retry a job without losing its history

A worker takes jobs from a SQLite queue, counts the words in each message and saves the result.

**Motivation** · A job fails on its first attempt. Submitting it as a new job would split its history across two records.

**Why it matters** · Retry updates the same row. After a restart, job 1 still shows two attempts and the completed result.

![SQLite worker with synchronized Haskell excerpts](04-job-worker.svg)

[Walkthrough](../apps/job-worker.md) · [Open in player](index.html#04-job-worker) · [Terminal recording](04-job-worker.cast)

## 05 · Open a shell inside a running watcher

A directory watcher scans a project tree and records added, changed and removed files.

**Motivation** · Use `:shell` to edit a file in the watched directory while the watcher keeps scanning in the background.

**Why it matters** · The `watch$` prompt runs a second console loop. After `exit`, the watcher remembers the edit and still ignores `build`.

![Directory watcher with synchronized Haskell excerpts](05-directory-watcher.svg)

[Walkthrough](../apps/directory-watcher.md) · [Open in player](index.html#05-directory-watcher) · [Terminal recording](05-directory-watcher.cast)

## 06 · What happens when a live reload fails?

A service records a heartbeat. A file sets its message and the time between ticks.

**Motivation** · An operator wants faster updates. A typo in the file could replace working settings with an invalid interval.

**Why it matters** · Validation happens before the swap. Rejecting 99 ms leaves the active settings and the restore point intact.

![Live configuration with synchronized Haskell excerpts](06-config-service.svg)

[Walkthrough](../apps/config-service.md) · [Open in player](index.html#06-config-service) · [Terminal recording](06-config-service.cast)

## 07 · Fly a graphical lander from a terminal

In Relay 07, a Gloss window draws the ship and advances its flight over a field of rocks.

**Motivation** · The pilot needs to try a descent in stages. How can the terminal steer while the window owns the simulation?

**Why it matters** · Gloss checks its mailbox before each tick, even when paused. Watch `step 220` move the ship to six metres.

![Gloss flight window and terminal with synchronized Haskell excerpts](07-gloss-game.svg)

[Walkthrough](../apps/gloss-game.md) · [Open in player](index.html#07-gloss-game) · [Terminal recording](07-gloss-game.cast) · [Window video](07-gloss-game.webm)

## 08 · Share one terminal between the game and its console

The Brick version of Relay 07 draws the ship, rocks and landing pad with text characters.

**Motivation** · The pilot needs a prompt on the same screen. Blocking for a whole line would also stop the flight display.

**Why it matters** · Brick handles one key at a time. The ship keeps moving as the pilot types `pause` and stops on Enter.

![Brick lander with synchronized Haskell excerpts](08-brick-game.svg)

[Walkthrough](../apps/brick-game.md) · [Open in player](index.html#08-brick-game) · [Terminal recording](08-brick-game.cast)

## 09 · Put a running file server into maintenance mode

The original `warp-static` executable serves files from a directory over HTTP using Warp.

**Motivation** · An operator needs to pause file service briefly and count every request, including the ones turned away.

**Why it matters** · One middleware hook can do both. The same URL returns 200, then 503, then 200. All three visits count.

Original app · [wai-app-static 3.1.9.1 · warp-static.hs](https://hackage.haskell.org/package/wai-app-static-3.1.9.1/src/app/warp-static.hs) · [Console adaptation](../../examples/App/Static.hs)

![Static server with synchronized Haskell excerpts](09-static-server.svg)

[Walkthrough](../apps/static-server.md) · [Open in player](index.html#09-static-server) · [Terminal recording](09-static-server.cast)

## 10 · Give HTTP and the console the same counter

Scotty’s `globalstate.hs` example lets web clients read a counter and increment it by one or two.

**Motivation** · An operator wants to set the live counter locally. A second copy of the state would drift away from the web app.

**Why it matters** · Both use the same `TVar`. Set 7 at the prompt, add 2 over HTTP, then add 3 locally. The HTTP client sees 12.

Original app · [Scotty 0.22 · globalstate.hs](https://hackage.haskell.org/package/scotty-0.22/src/examples/globalstate.hs) · [Console adaptation](../../examples/App/Scotty.hs)

![Scotty counter with synchronized Haskell excerpts](10-scotty-console.svg)

[Walkthrough](../apps/scotty-console.md) · [Open in player](index.html#10-scotty-console) · [Terminal recording](10-scotty-console.cast)

## 11 · What if a paused call needs another answer?

Workers A and B each calculate a velocity from a step count and a multiplier.

**Motivation** · A handler wants to try a different input and ask for approval while another worker is already waiting.

**Why it matters** · The queue serves B before A’s follow-up. With probes disabled, the same calculation runs straight through.

![Nested signals with synchronized Haskell excerpts](11-signal-console.svg)

[Walkthrough](../apps/signal-console.md) · [Open in player](index.html#11-signal-console) · [Terminal recording](11-signal-console.cast)

<!-- END sessions -->

## Replay in a terminal

The terminal-only tour lasts **3 minutes 22 seconds**. Use a terminal with
at least 80 columns and 24 rows. Space pauses and resumes, a period steps
one event while paused, and Ctrl+C exits. The player replays local files.
It does not launch servers or run the commands shown on screen.

```sh
nix run .#demos
nix run .#demos -- --speed 2
```

To replay a single recording with asciinema from the repository root, use
`nix develop .#demos -c asciinema play docs/demos/11-signal-console.cast`.
The combined [tour.cast](tour.cast) includes on-screen captions.

## How the recordings were made

[The recording script](../../demos/record.py) drives the built binaries
through pseudoterminals. It prepares temporary files and a fresh database,
issues real HTTP requests on loopback and opens the Gloss window on a virtual
X display. Brick includes the actual full-screen redraws. The scripts pace
typing and pauses for readability, color key lines and wrap long menus. The recordings use
[asciicast v2](https://docs.asciinema.org/manual/asciicast/v2/).

For Gloss, the recorder captures the real window at 20 frames per second.
It submits each command when Enter appears and timestamps the reply using
the same clock as the video. The final frame stays visible during `:quit`.
The offline player embeds the WebM and follows its playback time. The
Markdown animation uses the captured frames on the terminal’s SVG timeline.
Browsers that cannot decode the WebM use those same frames in the player.
Both versions work offline, including when you copy just the HTML file.

| Prompt | Who reads the line |
|---|---|
| Gold `$` | The recorder starts a program or runs a command in a separate shell. It draws the shell command over the waiting prompt, then restores the prompt. |
| `>` or `...` | The application reads a command or its continuation. |
| Green `watch$` | A [second application of the library](../apps/directory-watcher.md) reads each command inside the watcher. Type `exit` to return. |

## Refresh the demos

On Linux, run these commands from the project root. Re-recording updates the
numbered casts. Ports, timing, tick counts and flight frames can vary.

```sh
nix build
nix develop .#demos -c python3 demos/record.py
nix develop .#demos -c python3 demos/render.py
nix flake check
```

Pass one or more names to record only those sessions, for example
`python3 demos/record.py ticking brick-game signal-console` inside the
`demos` development shell. Recording `gloss-game` updates both its cast and
its WebM. The [renderer](../../demos/render.py) reads these recordings and
generates the SVGs, the captioned tour and the [offline player](../../demos/player.html).

Edit [the guide](../../demos/guide.json) to change a title, app description,
motivation or lesson. The renderer uses those fields in the player and
replaces the section between the sessions markers in this README.
The guide lists excerpts in display order. Each entry gives a
label, file, unique line prefix and line count. The `focus` list assigns one
excerpt key to each subtitle. The renderer reads the code directly from
those files and embeds each complete module once in the player. An optional
`reference` gives the link type, display name and URL of the original app or
inspiration. Set `"video": true` for a matching window recording with the
same basename as its cast. The renderer checks the frame count and duration.

The flake checks that these derived files match the recordings and source
and that asciinema decodes every cast.

On Linux, `nix flake check` also runs the browser test. Run just that test with
`nix develop .#demo-preview -c python3 demos/check_player.py`. It checks the
offline player in Chromium, including the narrow layout, playback controls,
the landing grid, scrolling, source text, and the exact bytes of each download.
It checks the visible subtitle and highlighted panel at every cue in both the
player and the standalone SVGs. For Gloss, it compares the ship’s position
in the video with every `status` reply and tests the SVG fallback.
