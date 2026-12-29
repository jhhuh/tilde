# Reconcile a directory

```mermaid
flowchart LR
  FS[tree] --> S[scan sizes and modification times]
  P[500 ms timer] --> S
  C[console] -->|refresh or change exclusions| S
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
1 files
> list
hello.txt
> exclude hello.txt
0 files
> changes
- hello.txt
> include hello.txt
1 files
> changes
- hello.txt
+ hello.txt
> exclude ../outside
error: expected a path below the root
```

Append to the file from another shell, wait for a scan or type `refresh`, then
inspect `changes` for `~ hello.txt`. Use `excluded` to list relative paths.
An excluded directory prunes its subtree. Symlink entries are skipped.

**Failure to try.** Rename the root during a session. A background scan records
a warning under `changes` and retains the last complete index. Restore the root
and refresh. This is a polling snapshot, so transient changes can disappear,
equal-size writes with identical timestamps can be missed, and a slow scan
holds the lock. Use a trusted tree. Checking symlinks separately from walking
the tree cannot protect against concurrent path substitution.

[Implementation](../../examples/App/Watch.hs) ·
[Recursive fixture, symlink and exclusion test](../../test/PracticalSpec.hs)
