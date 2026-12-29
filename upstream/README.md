# Reproducing the HTTP integrations

The [flake lock](../flake.lock) fixes nixpkgs at
`c043004d1c6985732bcc1cbc5a9c9aecbbb4e0f0`. The upstream check consumes the
`src` of each Haskell derivation. Cabal also specifies both versions exactly.
These are the original Hackage release archives.

| Source and credit | Archive SHA-256 (SRI) | Original file | Integration diff |
|---|---|---|---|
| [wai-app-static 3.1.9.1](https://hackage.haskell.org/package/wai-app-static-3.1.9.1), Michael Snoyman, [MIT notice](wai-app-static.LICENSE) | `sha256-C7gTp6CcurDQcKwHEIZ8oQOeJRgyt45MpjwTQeijvCw=` | [app/warp-static.hs](https://hackage.haskell.org/package/wai-app-static-3.1.9.1/src/app/warp-static.hs) | [41 added, 2 removed](wai-app-static.patch) |
| [Scotty 0.22](https://hackage.haskell.org/package/scotty-0.22), Andrew Farmer and contributors, [BSD-3-Clause notice](scotty.LICENSE) | `sha256-zrmYwSUCzWOciqWcW16o8mURmOYvL4bPGLi1oIe0uBw=` | [examples/globalstate.hs](https://hackage.haskell.org/package/scotty-0.22/src/examples/globalstate.hs) | [32 added, 5 removed](scotty.patch) |

## What changed

**warp-static** originally calls `runCommandLine (const id)`. The library
owns argument parsing, file settings, optional request logging, compression
and Warp. [Static.hs](../examples/App/Static.hs) supplies middleware through
that hook, defaults the upstream host option to loopback and races the server
with the local console. The counter includes attempted requests even in
maintenance. The hook cannot retract an admitted response. The current
directory is served by default. [Walkthrough](../docs/apps/static-server.md).

**globalstate** originally calls `scottyT 3000` with a `ReaderT` runner over
a single `TVar AppState`. [Scotty.hs](../examples/App/Scotty.hs) obtains the WAI
application via `scottyAppT` and passes it to Warp with an explicit loopback
address. The runner also serves operator commands. The routes, redirects,
logging and state helpers stay intact. The counter is process-local and a
concurrent reset can replace an increment. [Walkthrough](../docs/apps/scotty-console.md).

## How to audit

```sh
nix flake check -L
git apply --numstat upstream/*.patch
```

[verify.sh](verify.sh) unpacks the archives in an isolated build, applies each
patch with zero fuzz and compares the resulting file byte for byte with the
module in `examples/App`. It checks the license files against the releases too.
The package check compiles those same modules and exercises both integrations
on loopback. The flake installs the notices under `share/doc/repl-theory`.

Each adapted module exports `main` and `attach` so tests can access the hook
and dispatcher. The two-line executable entry points, shared
[console](../examples/App/Console.hs), Cabal declarations and tests are outside
the upstream diff. Patch counts measure changed lines, including headers and
blank lines. The [comparison](../notes/09-comparison.md) separates that metric
from the full example sizes.
