# Attach to warp-static

The original [warp-static.hs in wai-app-static 3.1.9.1](https://hackage.haskell.org/package/wai-app-static-3.1.9.1/src/app/warp-static.hs)
serves a directory over HTTP. Can an operator pause file service and still
count the requests that arrive during maintenance? [The adaptation](../../examples/App/Static.hs)
uses the middleware hook where the original passes `const id` to
`runCommandLine`. Watch the same URL return 200, 503 and 200 again.

![Turn maintenance on and off while requesting the same file](../demos/09-static-server.svg)

[Watch with source and subtitles](../demos/index.html#09-static-server) ·
[Terminal recording](../demos/09-static-server.cast) · [All sessions](../demos/README.md)

Run these commands in a shell. The static server uses the upstream argument
parser, file settings, index and MIME handling. The default host is loopback.
Choose a dedicated root. Files served here require no authentication.

```sh
d=$(mktemp -d)
printf Hello > "$d/hello.txt"
nix run .#static-server -- -d "$d" -p 8080
```

```mermaid
flowchart LR
  H[Warp request] --> G[WAI middleware]
  G <-->|count and sample mode| S[TVar]
  C[console] <--> S
  G -->|open| A[upstream static application]
  G -->|maintenance| U[503]
```

Use `curl -i http://127.0.0.1:8080/hello.txt` in a second terminal at each
indicated point. Request lines below abbreviate the HTTP output.

```text
GET /hello.txt    200 Hello
> maintenance
ok
GET /hello.txt    503 maintenance
> resume
ok
GET /hello.txt    200 Hello
> status
requests=3 maintenance=False
> pause
error: unknown command or arguments (try help)
```

**Failure boundary.** Maintenance denies new requests at the middleware.
An already admitted transfer can finish. Missing files still get the upstream
404 while open. The count includes denied requests and misses. It measures
admission attempts, independent of bytes delivered. A browser may make extra
requests. The TVar resets on restart. `:quit` closes the server. Avoid
`--host` overrides unless you intend to change exposure.

[Patch and provenance](../../upstream/README.md) ·
[Adaptation](../../examples/App/Static.hs) ·
[Parallel requests against real files](../../test/HttpSpec.hs) ·
[Executable smoke test](../../test/smoke.py)
