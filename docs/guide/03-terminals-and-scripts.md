# 3. Terminals and scripts

The same [loop](../../src/Tilde/Loop.hs) consumes a finite test script and an
interactive terminal session. The important decision for a test is where to
observe a reply. Capturing `Response` retains more information than capturing
the final characters printed to stdout.

## One read may need several chunks

[Raw](../../src/Tilde/Read.hs) requests one chunk with a `Fresh` or `Continue`
prompt. `Read` accumulates the chunks locally. `Parse` examines the accumulated
input and returns `Incomplete`, `Invalid`, `QuitCmd` or `Complete`. The generic
instance can therefore work over either a list or stdin.

```haskell
instance (Interp (Raw i) m, Parse i cmd) => Interp (Read i cmd) m
```

Try `take \` followed by `lamp` on the next line. The continuation prompt
appears once and the evaluator sees one `CTake "lamp"`. EOF in that second
position produces `NoParse` for the partial input. The next fresh EOF ends the
loop silently. [ReadSpec](../../test/ReadSpec.hs) checks both the verdict and the
prompts. This simple implementation reparses a growing list. Large inputs
would justify incremental parsing and an explicit size limit.

## Two observation points

| Operation | [Terminal](../../src/Tilde/IO.hs) | [Pure](../../src/Tilde/Pure.hs) |
|---|---|---|
| `Raw` | write and flush prompt, check EOF and read | pop one element of `inputs` |
| `Print` | render payload, format whole response, print line | append payload-rendered `Response` to `outputs` |
| `Try` | catch exceptions except `SomeAsyncException` | inspect `Either` and restore the old session on failure |
| State | a live `StateT` run or a referenced host | `StateT (Sess i o st) (Either Err)` |

The renderer eliminates the existential command and reply. The surrounding
constructors still distinguish failed parses, rejected commands and farewell.
[Print](../../src/Tilde/Print.hs) supplies the default textual layout.

For a concrete experiment, open `nix develop -c cabal repl lib:tilde`.
With the modules loaded, evaluate the following in GHCi.

```haskell
:unset +m
import Data.Proxy
import Tilde.Example.World
import Tilde.Example.Wrap
import Tilde.Pure
import Tilde.Core
let runWorld = runSession (Proxy :: Proxy Console) world0 :: [String] -> ([Response String String], World)
let (trace, final) = runWorld ["take sword", "take lamp", ":quit"]
(trace, moves final, bag final)
```

The result is `([Failed "no sword here",Answer "took lamp",Bye],1,["lamp"])`.
The test observes a successful item transfer and one counted move after two
attempts. [WorldSpec](../../test/WorldSpec.hs) explains why this depends on the
chosen error stack.

## Where equivalence ends

Matching a pure trace establishes agreement on the script and those observations.
It cannot establish that prompts were flushed, that a thread was scheduled or
that SQLite committed. [PracticalSpec](../../test/PracticalSpec.hs) uses real
temporary files and databases for that reason. [The smoke test](../../test/smoke.py)
exercises installed frontends. For Brick, events already deliver the input.
It calls `runCommand` on a completed read, preserving the same response cases
without asking the event handler to block on a second source of input.

[Next, decide who schedules a command](04-quake.md).
