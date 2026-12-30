# 8. Practical integration patterns

Start with a read-only operation such as `status`. Locate the state it must
observe. Before adding writes, choose who is allowed to mutate that state and
what a successful reply commits to. These choices suggest one of three paths.

## 1. Call the host's operations

[App.Console](../../examples/App/Console.hs) takes a dispatcher with type
`[String] -> IO String`. For a service that already exposes safe functions,
construct the dispatcher where the resource is allocated. The following
sketch follows the pattern used by the static server.

```haskell
(gate, commands) <- attach
race_ (runCommandLine (const gate)) (console "status | maintenance | resume" commands)
```

The command and request paths close over one `TVar`. Each request atomically
increments a count and samples maintenance mode. It then calls WAI outside STM.
A request admitted before a mode change is allowed to complete. If maintenance
had to wait for all active transfers, this implementation would need a second
counter and a way to observe transfer completion.

The same structure works with [Scotty](../../examples/App/Scotty.hs).
Give `runActionToIO` the polymorphic signature `WebM a -> IO a`. Its HTTP use
specializes the result to a WAI response, while the console needs an integer
or unit. Both call the original `gets` and `modify`. An `add` operation must
perform one atomic update. Reading with `gets` and later writing with `modify`
would lose concurrent increments.

Use `race_` only when either component finishing should end the other. In these
demos EOF stops the service and a failed server start terminates the console.
An application that must survive logout needs a different supervisor.
Bracket handles outside the race, as [Jobs](../../examples/App/Jobs.hs) does with
its SQLite connection.

### Hand the terminal to a nested loop

The [directory watcher](../apps/directory-watcher.md) lets a command run
a second application of the same library on the calling thread.

```haskell
let dispatch [":shell"] = shell path >> rescan w id
    dispatch ws = command w ws
```

[The shell](../../examples/App/Shell.hs) runs `repl @Input (commands root)`.
Its input type selects a new `Raw` instance and its parser passes each line
intact to a child process. Its endpoint returns the process exit code.
The child already writes its output to the terminal, so the printer only
needs to report failures. The inner `QuitCmd` ends one call to `repl`.
The outer command then returns the new file count and the original prompt
resumes. There is always one reader of stdin. The independent polling loop
keeps running because the outer command holds no snapshot lock during the
nested session.

## 2. Preserve a single owner

When the state is passed between callbacks, prefer handing commands to that
owner. The essential call path in [Gloss](../../examples/App/Gloss.hs) is

```haskell
-- Terminal thread
repl @String (endpoint mb)

-- Update callback
frameStep mb f = tick <$> execStateT (drain mb) f
```

Use `withMailbox` around the host lifetime, start the terminal with `withAsync`,
and supervise it. Keep the UI thread available while a submitter waits. Drain
before or after an update according to the invariant the operator should see.
Here an edit changes the upcoming frame. `step` deliberately requires pause
so the automatic tick cannot immediately add a second frame.

If the host is already a reified program, `withServer` provides the worker,
the region and the join. Use `restrict` to hand the frontend only the
operations it should expose. An unbounded source of work or a noninterruptible
operation deserves explicit admission and shutdown design before either
adapter is used.

## 3. Reuse the existing event loop

[Brick](../../examples/App/Brick.hs) keeps an optional edit buffer in the panel.
Keystrokes edit that buffer while timer events continue to advance the world.
On Enter, [enter](../../examples/App/Flight.hs) parses the line and runs one
`runCommand` against `local` under `runStateT`. It returns a reply and the next
world. The normal Brick redraw displays both. This is safe for short operations.
A database query would warrant a worker and a completion event instead.

## Decide where validation happens

A syntactic check can occur while parsing. An invariant depending on current
state must be checked at the point of mutation. The configuration reader can
parse a file outside STM because validity depends only on the candidate. It
saves the actual current configuration inside the transaction. The job worker
checks `status='failed'` in the SQL update itself. Check and update in separate
transactions would permit intervening work.

## A minimal acceptance test

1. Assert that a change made through the application's normal interface is
   visible through the console and vice versa.
2. Fail a command after making a partial change. Inspect every affected store.
3. Arrange for a request to be in flight at shutdown. Check what each waiter
   observes and verify cleanup has completed before the owner returns.
4. Run the actual frontend. A pure trace misses terminal buffering, event
   routing and errors at the point the server binds a socket.

The [comparison](09-comparison.md) shows how much of this scaffolding each
application needed.
