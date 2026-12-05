# ADR-0036 — sing-box has no QUIC header or key

| Field | Value |
|-------|-------|
| Status | Accepted; refines 0031 |
| Date | 2026-12-06 |
| Affects | 03 FR-PRX-002, 04 §4, 07 §2.1, 07 §3.2, 08 §6; refines ADR-0031 |

## Context

A VMess link stores the QUIC header in `type` and the key in `path`.
A share link stores `quicSecurity` and `key`, and often puts the key in
`path`. sing-box 1.14 accepts transport type `quic` and rejects every
other field on that object. Dropping the header and the key still
emits `{type:quic}`, which is a different handshake. xray 26 removed
`quic` entirely (ADR-0031).

## Decision

A subscription node whose transport is `quic` and which sets a key, a
path, or a header other than `none` is omitted from the sing-box
render, from the labels written with it, and from the probe. A plain
`quic` node, with no key and no such header, stays on sing-box as type
`quic` only. xray still omits every `quic` node. A manual `quic` node
that sets a key, a path, or a header other than `none` fails evaluation
on sing-box. A manual `quic` node still fails evaluation on xray
(ADR-0031). The empty-selector rule in ADR-0029 still applies.

## Consequences

A subscription that mixes a keyed `quic` node with a plain `quic` node
refreshes on sing-box. The keyed node is absent. A subscription that is
only that keyed node does not replace a working sing-box config with
`direct`. xray does not gain a `quic` outbound.

## Alternatives considered

Write the key on the sing-box transport — rejected. sing-box 1.14
rejects the field, and one node blocks the rest of the file.

Dial the node as bare `quic` — rejected. The server published a header
and a key. The handshake is not that node.
