# Relay 07 in Brick

This version of the [Gloss lander](gloss-game.md) shares one terminal
between flight and command entry. Watch the ship keep moving while the
pilot types `pause`. Brick handles each key as an event, so the clock can
still advance before the pilot presses Enter.

![Open the prompt in flight and land on the pad](../demos/08-brick-game.svg)

[Watch with source and subtitles](../demos/index.html#08-brick-game) ·
[Terminal recording](../demos/08-brick-game.cast) · [All sessions](../demos/README.md)

Run `nix run .#brick-game` in a terminal of at least 70 columns and 24 rows.
The ship is `A`, rocks are `O` and the landing pad is `=`. The
[flight manual](gloss-game.md#flight-manual-for-both-games) applies here too.
The board rounds positions to character cells. The simulation uses the same
unrounded coordinates as Gloss.

```mermaid
flowchart LR
  K[Vty keys] --> E[Brick event loop]
  B[one-slot tick channel] --> E
  E -->|Enter| C[parse and runCommand via local]
  C --> S[panel with flight, prompt and reply]
  E -->|tick or thrust| S
  S --> D[draw terminal]
```

Press `:` to open the prompt. Type a command without the opening colon and
press Enter. Press `:` again for the next command. Escape discards a line.
Here is a session with the reply area shown below each submitted line.

```text
> velocity 2 -1
ok
> step 10
ok
> status
Paused  #10  x11.0 y16.5  vx2.0 vy-1.2  g0.40  fuel 50
rocks (20.0,12.0) (34.0,6.0) (44.0,14.0)
> step 0
error: step must be 1..1000
> reset
ok
```

Press Space to launch. Try opening the prompt during flight. The ship keeps
moving and typing `w` edits the prompt without firing a thruster. Submit
`pause` to hold position. `help` also lists `gravity 0.4`, `spawn obstacle`
and `resume`. Press `q` outside the prompt or submit `:quit` inside it.

**Failure boundary.** Commands run synchronously in the event handler. The
step limit caps work from one input. A slow external operation here would
freeze drawing. The clock drops ticks when its slot is full, so overload
slows simulation time. A terminal redraw can hide older replies.

[Brick adapter](../../examples/App/Brick.hs) ·
[Prompt and deterministic replay tests](../../test/FlightSpec.hs) ·
[PTY smoke test](../../test/smoke.py)
