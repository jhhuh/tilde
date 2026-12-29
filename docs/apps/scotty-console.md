# Attach to Scotty globalstate

Start `nix run .#scotty-console -- 3000`. The console and every HTTP handler
use the same `ReaderT` runner. The runner closes over one allocated `TVar`.

```mermaid
flowchart LR
  H[Warp] --> R[Scotty routes]
  R --> W[WebM in ReaderT]
  C[operator commands] --> W
  W <--> T[TVar AppState]
```

In a second terminal run `curl -i http://127.0.0.1:3000/plustwo` after
`set 7`. Run `curl http://127.0.0.1:3000/` to read the value. A representative
exchange follows, with the upstream request logger omitted.

```text
> set 7
ok
GET /plustwo    302 Location: /
> status
9
GET /           200 9
> add 3
ok
> set x
error: unknown command or arguments (try help)
> status
12
```

**Failure boundary.** Malformed integers fail before writing. `/plusone` and
`/plustwo` increment in one STM update and redirect as before. Following a
redirect issues another request, which can observe later changes. A concurrent
`set` deliberately replaces prior increments. The counter uses machine `Int`
and can overflow. State lasts until exit. Request logs can interleave with the
prompt. The console stays on stdin and `:quit` stops both sides.

[Patch and provenance](../../upstream/README.md) ·
[Adaptation](../../examples/App/Scotty.hs) ·
[Concurrent increment test](../../test/HttpSpec.hs) ·
[Executable smoke test](../../test/smoke.py)
