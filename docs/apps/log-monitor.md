# Follow a growing log

The monitor follows a file while another process writes to it. Pause the
reader to inspect errors and let the writer append two more lines. When
reading resumes, both lines count and only the disk error matches the filter.

![Filter two lines appended to a live log](../demos/03-log-monitor.svg)

[Watch with source and subtitles](../demos/index.html#03-log-monitor) ·
[Terminal recording](../demos/03-log-monitor.cast) · [All sessions](../demos/README.md)

The console stays quiet until asked. A poller advances a byte cursor, preserves
a partial final line and retains the last 20 matches. Only complete lines count.
This keeps new messages from appearing in the middle of a typed command.

```mermaid
flowchart LR
  F[file] --> P[200 ms poll]
  P --> M[MVar holding cursor, counts and tail]
  T[console] <-->|filter, pause, read| M
```

```sh
d=$(mktemp -d)
printf 'alpha\nbeta\n' > "$d/events"
echo "$d/events"
nix run .#log-monitor -- "$d/events"
```

```text
> counts
following lines=2 matched=2 filter=""
> tail
alpha
beta
> filter ERR
filter="ERR"
> pause
paused
```

In another shell append `printf 'ERROR\nignored\n' >> /path/printed/above`,
substituting the printed path. Type `resume`, then `counts` after a poll.
Expect four lines and one match. `tail` shows `ERROR`. An empty `filter` clears
the substring. Each filter change resets matched count and history, leaving
the total alone. `:quit` ends the poller.

**Failure to try.** Rename the file. `counts` shows the read error after a poll.
Replace it with a shorter file and the cursor restarts at zero. Offset tracking
cannot detect every rotation or truncate-and-regrow between polls. Input is
byte-oriented (Char8), reads are capped at 64 KiB per poll and a very long
unterminated line can grow the fragment indefinitely. Use trusted log files.

[Implementation](../../examples/App/Log.hs) ·
[Missing file, split line, pause, filter and truncation test](../../test/PracticalSpec.hs)
