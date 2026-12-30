# Tilde guide

The [recorded sessions](../demos/README.md) show what each console does.
These chapters follow the corresponding Haskell code and tests.

## Build a console

Start with a read-only command such as `status`. Find the state it must
observe, then choose where commands that change that state can run.

| Question | Chapter |
|---|---|
| How do I expose a subset of an existing API? | [2. Wrap a DSL or application](02-wrapping-an-existing-dsl.md) |
| How can a test script run the same commands as a person? | [3. Terminals and scripts](03-terminals-and-scripts.md) |
| How does the application keep ticking while I type? | [4. Scheduling and the Quake console](04-quake.md) |
| What survives a failed command or a stopped worker? | [5. Recovery and lifetimes](05-recovery-and-lifetimes.md) |
| Should I use a dispatcher, a mailbox or a UI event handler? | [8. Integration patterns](08-integration.md) |

For a second prompt inside a command, follow the [directory watcher's shell](../apps/directory-watcher.md#one-console-inside-another).
For handlers that can themselves suspend, see the [signal queue](../apps/signal-console.md).

## Understand the design

Start with the type of [`repl`](../../src/Tilde/Loop.hs). Check which
properties follow from its implementation and which depend on the host.

| Question | Chapter |
|---|---|
| How many submissions can one read produce? | [1. The command loop](01-command-loop.md) |
| How do command and reply types describe a client and its interpreter? | [6. Coalgebras and composition](06-coalgebras-and-composition.md) |
| When would a simpler interface suffice? | [7. Limits of the abstraction](07-critical-review.md) |

## Compare the examples

[Chapter 9](09-comparison.md) compares all eight integrations by code size,
state ownership and failure behaviour. [Chapter 10](10-guidelines.md) gives
a checklist for choosing a design and testing its limits.
