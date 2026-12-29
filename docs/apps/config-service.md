# Reload a live configuration

A heartbeat records a tick count and the last message it used. An operator
wants to change its pace without restarting the service. Watch what happens
when a typo sets the interval to 99 ms. The service rejects the file and
keeps both the active settings and the previous version.

![Reload settings and recover from an invalid change](../demos/06-config-service.svg)

[Watch with source and subtitles](../demos/index.html#06-config-service) ·
[Terminal recording](../demos/06-config-service.cast) · [All sessions](../demos/README.md)

The heartbeat reads one complete configuration per tick. A period change
takes effect at the next tick, after the previous sleep.

```mermaid
flowchart LR
  F[candidate file] --> V[read and validate]
  C[console] --> V
  V -->|reload only| S[TVar with active and previous config]
  C <-->|restore or status| S
  H[heartbeat] <--> S
```

```sh
d=$(mktemp -d)
printf 'message=hello\nintervalMs=200\n' > "$d/settings"
echo "$d/settings"
nix run .#config-service -- "$d/settings"
```

```text
> validate
message="hello" intervalMs=200
> reload
message="hello" intervalMs=200
```

Inspect `status` to see the live values, `ticks` and `last`. In another shell
edit the printed file to use `intervalMs=99`. Then try the following commands.

```text
> reload
error: expected message (1..80 chars) and intervalMs (100..60000), once each
> restore
message="ready" intervalMs=1000
> restore
error: no previous configuration
```

**Why the backup survives.** Startup uses defaults. Validation reads the file
without publishing it. Reload reads it again and checks both fields, rejecting
unknown or duplicate keys. A single STM transaction installs the candidate and
saves the prior configuration. A failed read or validation leaves both intact.
Restore consumes the backup and leaves the file alone. There is one writer, no
durable history and no lock against a concurrent file editor. Replace a complete
file atomically if readers must never see a partial edit.

[Implementation](../../examples/App/Config.hs) ·
[Heartbeat, failed reload and restore test](../../test/PracticalSpec.hs)
