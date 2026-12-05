# ADR-0035 — gRPC multi mode

| Field | Value |
|-------|-------|
| Status | Accepted; refines 0034; XHTTP mode and extra are refined by ADR-0037 |
| Date | 2026-12-06 |
| Affects | 03 FR-PRX-002, 04 §4, 07 §2.1, 07 §3.2, 08 §6; refines ADR-0034 |

## Context

A VMess link stores the gRPC mode in `type` and the service name in
`path`. A share link stores the mode in `mode`. The values are `gun`
and `multi`. xray 26 reads `grpcSettings.multiMode`. Unset, that bool
is false and the handshake is `gun`. sing-box 1.14 accepts
`service_name` and rejects any other field on that transport. Writing
`mode` fails `sing-box check` for the whole file. Leaving `multi` off
the xray config dials `gun`, which is a different handshake.

## Decision

A subscription node whose transport is `grpc` and whose mode is `multi`
is omitted from the sing-box render, from the labels written with it,
and from the probe. xray renders that node with `multiMode` set.
`gun` and an unset mode stay on both engines, and xray leaves
`multiMode` unset. Any other mode is omitted from both renders. A
manual node with mode `multi` fails evaluation on sing-box. A manual
mode other than `gun` or `multi`, or a mode on a transport that is not
`grpc`, fails evaluation. The empty-selector rule in ADR-0029 still
applies.

## Consequences

A subscription that mixes a `multi` node with a `gun` node refreshes on
sing-box. The `multi` node is absent. xray dials it with `multiMode`.
A subscription that is only that `multi` node does not replace a
working sing-box config with `direct`.

## Alternatives considered

Write `mode` on the sing-box transport — rejected. sing-box 1.14
rejects the field, and one node blocks the rest of the file.

Dial the node as `gun` — rejected. The server published `multi`. The
handshake is not that node.
