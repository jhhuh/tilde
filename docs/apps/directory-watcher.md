# Reconcile a directory

The watcher compares snapshots of a project tree. To see whether it catches
an edit, open a shell inside the watcher with `:shell`. The poller keeps
running while you edit a file at `watch$`. Back at the outer prompt,
`changes` shows the edit alongside the earlier exclusion of `build`.

![Exclude a subtree and detect an edit](../demos/05-directory-watcher.svg)

[Watch with source and subtitles](../demos/index.html#05-directory-watcher) ·
[Terminal recording](../demos/05-directory-watcher.cast) · [All sessions](../demos/README.md)

```mermaid
flowchart LR
  FS[tree] --> S[scan sizes and modification times]
  P[500 ms timer] --> S
  C[console] -->|refresh or change exclusions| S
  C -->|:shell| N[nested repl]
  N -->|one sh per line| FS
  N -->|exit or :quit| C
  S --> M[MVar holding index and last 50 changes]
  M -->|list or changes| C
```

```sh
d=$(mktemp -d)
printf 'Hello' > "$d/hello.txt"
echo "$d"
nix run .#directory-watcher -- "$d"
```

The first snapshot establishes a baseline. The following session distinguishes
index membership from existence on disk.

```text
> refresh
1 file
> list
hello.txt
> exclude hello.txt
0 files
> changes
- hello.txt
> include hello.txt
1 file
> changes
- hello.txt
+ hello.txt
> exclude ../outside
error: expected a path below the root
```

Use `excluded` to list relative paths.
An excluded directory prunes its subtree. Symlink entries are skipped.

## One console inside another

Continue in the same terminal. At `watch$`, each line runs in a fresh
`sh -c` with the watched directory as its working directory. The watcher
keeps polling. When the inner loop returns, the outer command scans once
more so even a quick edit appears in `changes`.

```text
> :shell
Shell in /tmp/example | fresh sh per line | exit or :quit to return
watch$ echo ' again' >> hello.txt
watch$ cat hello.txt
Hello again
watch$ exit
1 file
> changes
- hello.txt
+ hello.txt
~ hello.txt
> :quit
bye
```

The path in the banner will be your temporary directory.
[Watch.main](../../examples/App/Watch.hs) calls
[App.Shell.shell](../../examples/App/Shell.hs) from its local dispatcher.
The inner `repl @Input` has its own prompt, parser, endpoint and printer.
It passes the original line through to the shell so quotes, redirections
and pipelines work. A nonzero exit status leaves the inner prompt open.
Both `exit` and `:quit` return control to the watcher. Only the outer
`:quit` stops the watcher.

Use this feature only at a trusted local terminal. The shell has your
permissions and can access files outside the watched tree. Child processes
receive no terminal input. Shell variables and `cd` changes last for one
line. Piped watcher input rejects `:shell`, and the reusable `command`
function has no shell operation.

## Scan failures

**Failure to try.** Rename the root during a session. A background scan records
a warning under `changes` and retains the last complete index. Restore the root
and refresh. This is a polling snapshot, so transient changes can disappear,
equal-size writes with identical timestamps can be missed, and a slow scan
holds the lock. Use a trusted tree. Checking symlinks separately from walking
the tree cannot protect against concurrent path substitution.

[Implementation](../../examples/App/Watch.hs) ·
[Recursive fixture, symlink and exclusion tests](../../test/PracticalSpec.hs) ·
[Nested terminal test](../../test/smoke.py)
