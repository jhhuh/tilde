# Relay 07 in a Gloss window

The game window owns the ship’s position and draws the flight. A pilot
using a separate terminal needs to change course without interrupting
the window’s event loop. Watch the ship cross the rocks, pause above the
green pad and descend in two stages.

![The recorded Gloss window and its terminal in sync through touchdown](../demos/07-gloss-game.svg)

[Watch with source and subtitles](../demos/index.html#07-gloss-game) ·
[Window video](../demos/07-gloss-game.webm) ·
[Terminal recording](../demos/07-gloss-game.cast) · [All sessions](../demos/README.md)

The player keeps the window and terminal on one clock through pauses,
seeks and speed changes. A `status` reply is a snapshot. While the ship
is flying, the window keeps updating after the terminal prints that reply.
At `step 220`, the paused game advances eleven seconds of simulated time
in one command. The last six metres play out in real time after `resume`.

Run `nix run .#gloss-game` from a terminal on a graphical desktop with OpenGL.
Keep the terminal available. The window owns flight state, and the terminal
can inspect or change it while the window keeps drawing.

```mermaid
flowchart LR
  T[terminal thread] -->|enqueue| Q[STM mailbox]
  Q -->|drain before tick| W[Gloss frame callback]
  W -->|typed reply| T
  K[window keys] --> W
  W --> F[flight state] --> R[draw]
```

## Flight manual for both games

You start paused at (10,17), drifting right. Use **Space** to launch or pause,
**a** and **d** for sideways impulses, **w** for upward thrust and **r** to
reset. Each impulse spends one of 50 fuel units. Avoid the amber rocks,
stay inside the 60 by 20 metre field and land on the green pad at x = 42…52.
Touch down with horizontal speed at most 1 m/s and vertical speed at most
1.5 m/s. Use short bursts to brake. Landing or crashing stops physics until
reset. Each simulation tick represents 50 ms.

Try these commands in the terminal before launching.

```text
> step 10
ok
> status
Paused  #10  x11.0 y17.0  vx2.0 vy-0.2  g0.40  fuel 50
rocks (20.0,12.0) (34.0,6.0) (44.0,14.0)
> gravity 0.4
ok
> velocity 2 -1
ok
> spawn obstacle
ok
> gravity -1
error: gravity must be 0..5
> resume
ok
> step
error: pause before stepping
```

Use `pause` then `step` for one frame. `reset` returns to the paused initial
state. `help` lists the vocabulary. `:quit` or terminal EOF asks the window to
exit at the next update.

**Failure boundary.** A rejected edit leaves the simulation unchanged. Draining
continues even when time is paused. A stalled window cannot service commands.
A reply reports the state at that command, before the ordinary frame tick.
This discrete model uses a point collision check per frame. Extreme impulses
can skip contacts. Frame rate and keyboard repetition depend on the frontend.

[Gloss adapter](../../examples/App/Gloss.hs) ·
[Shared flight rules](../../examples/App/Flight.hs) ·
[Headless adapter tests](../../test/FlightSpec.hs) ·
[Window and keyboard smoke test](../../test/smoke.py)
