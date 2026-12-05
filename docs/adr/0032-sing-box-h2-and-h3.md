# ADR-0032 — sing-box renders h2 as http and omits h3

| Field | Value |
|-------|-------|
| Status | Accepted; refines 0031; other transports sing-box 1.14 cannot speak are refined by ADR-0033 |
| Date | 2026-12-06 |
| Affects | 03 FR-PRX-002, 04 §4, 07 §2.1, 07 §11.4, 08 §6; refines ADR-0031 |

## Context

ADR-0031 omits `http`, `h2`, `h3`, and `quic` from an xray render.
sing-box 1.14 still speaks `http` and `quic`. It does not speak a
transport type named `h2` or `h3`. v2ray share links call the HTTP
transport `h2`. Emitting that string fails `sing-box check` for the
whole file, and the refresh keeps the previous engine.

## Decision

sing-box renders a node whose transport is `h2` as transport `http`,
with the same host and path. sing-box omits a subscription node whose
transport is `h3` from that render, from the labels written with it,
and from the probe that runs for that render. A manual `h3` node fails
evaluation. The empty-selector rule in ADR-0029 still applies. xray
still omits `h2` and `h3` (ADR-0031).

## Consequences

A subscription that mixes `h2` with websocket refreshes on sing-box.
The `h2` node is an `http` outbound. An `h3` node is absent. A
subscription that is only `h3` does not replace a working sing-box
config with `direct`.

## Alternatives considered

Leave the type as `h2` — rejected. sing-box 1.14 rejects it, and one
node blocks the rest of the file.

Render `h3` as `quic` — rejected. That dials a different transport
than the server publishes.
