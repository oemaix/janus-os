# ADR-0033 — sing-box transport whitelist

| Field | Value |
|-------|-------|
| Status | Accepted; refines 0032; mKCP header and seed are refined by ADR-0034 |
| Date | 2026-12-06 |
| Affects | 03 FR-PRX-002, 04 §4, 07 §2.1, 07 §11.4, 08 §6; refines ADR-0032 |

## Context

ADR-0032 renders `h2` as sing-box `http` and omits `h3`. sing-box 1.14
still rejects every other name that is not `http`, `ws`, `quic`,
`grpc`, or `httpupgrade`. One `xhttp`, `splithttp`, `kcp`, `mkcp`, or
`websocket` node fails `sing-box check` for the whole file, and the
refresh keeps the previous engine. xray 26 loads `xhttp`, `splithttp`,
`kcp`, `mkcp`, and `websocket`.

## Decision

sing-box renders `websocket` as `ws`, with the same path and host.
`tcp` and `raw` are no transport object. A subscription node whose
transport is anything else, including `xhttp`, `splithttp`, `kcp`, and
`mkcp`, is omitted from the sing-box render, from the labels written
with it, and from the probe. A manual node with one of those transports
fails evaluation. `h3` stays as ADR-0032. The empty-selector rule in
ADR-0029 still applies. xray still speaks `xhttp`, `splithttp`, `kcp`,
and `mkcp`.

## Consequences

A subscription that mixes websocket, xhttp, and a plain VLESS node
refreshes on sing-box. The websocket node is a `ws` outbound. The xhttp
node is absent. A subscription that is only xhttp does not replace a
working sing-box config with `direct`. The same file still carries
xhttp on xray.

## Alternatives considered

Emit the type and let `sing-box check` fail — rejected. One node blocks
the rest of the file.

Render `xhttp` as `http` or `ws` — rejected. That dials a different
transport than the server publishes.
