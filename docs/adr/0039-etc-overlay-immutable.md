# ADR-0039 — `/etc` overlay has no writable upper

| Field | Value |
|-------|-------|
| Status | Accepted; refines ADR-0003 |
| Date | 2026-12-21 |
| Affects | *04* §5.1, *05* §2, *05* §4, ADR-0003 |

## Context

ADR-0003 keeps one persistent read-write partition at `/var` and puts
`/run` and `/tmp` on tmpfs. Its Decision also said the `/etc` upper is
tmpfs. The tree sets `system.etc.overlay.enable = true` and
`system.etc.overlay.mutable = false`. That overlay has the
store-generated tree as its lower directory and no writable upper. A
write to `/etc` fails. Persistent files stay bind-mounted from
`/var/lib/janus/etc`.

A tmpfs upper would accept those writes and drop them at reboot. A unit
that creates a directory under `/etc` at start, including Avahi with
`ConfigurationDirectory=avahi/services`, then fails on the immutable
overlay (T-0238).

## Decision

`/etc` is `system.etc.overlay` with `mutable = false`. The overlay has
no writable upper. A write to `/etc` fails. `/run` and `/tmp` stay
tmpfs. Persistent `/etc` files stay bind-mounted from
`/var/lib/janus/etc`.

## Consequences

* A unit that writes under `/etc` at start fails. Avahi unsets
  `ConfigurationDirectory` so it does not create `/etc/avahi/services`
  (T-0238).
* NixOS's writable-`/etc` assumption stays handled by the overlay. The
  lower directory is the store-generated tree.
* ADR-0003 still fixes the partition layout, f2fs, and the single
  read-write `/var`. This record replaces only the `/etc` upper sentence.

## Alternatives considered

* **tmpfs upper, as ADR-0003 first wrote** — writes succeed until reboot
  and then disappear. The running `/etc` is no longer the store tree.
* **tmpfs `/etc` with a copied tree** — a second writable `/etc` beside
  the overlay. Persistent files would still need the bind mounts, and a
  write would survive only until reboot.
* **`mutable = true`** — NixOS then mounts a writable upper. That is the
  tmpfs upper under another name.
