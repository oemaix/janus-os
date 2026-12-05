# ADR-0034 — xray 26 removed mKCP header and seed

| Field | Value |
|-------|-------|
| Status | Accepted; refines 0033; gRPC multi mode is refined by ADR-0035 |
| Date | 2026-12-06 |
| Affects | 03 FR-PRX-002, 04 §4, 07 §2.1, 07 §3.2, 08 §6; refines ADR-0033 |

## Context

ADR-0033 leaves `kcp` and `mkcp` on xray. xray 26 removed the mKCP
header and the seed. A config that still sets `kcpSettings.header` or
`kcpSettings.seed` fails `xray run -test` for the whole file. A share
link publishes those two values as `headerType` and `seed`. Dropping
them dials a different node. Writing them blocks every other node.

## Decision

A subscription node whose transport is `kcp` or `mkcp` and which sets a
seed, or a header other than `none`, is omitted from the xray render,
from the labels written with it, and from the probe. A node with
neither still renders as `kcp` or `mkcp` without those fields. A manual
node that sets one fails evaluation. sing-box still omits every `kcp`
and `mkcp` node (ADR-0033). The empty-selector rule in ADR-0029 still
applies.

## Consequences

A subscription that mixes a seeded `kcp` node with a plain VLESS node
refreshes on xray. The seeded node is absent. A subscription that is
only that seeded node does not replace a working xray config with
`direct`.

## Alternatives considered

Write the header and the seed — rejected. xray 26 rejects the fields,
and one node blocks the rest of the file.

Dial the node without them — rejected. The server published a different
header or seed. The handshake is not that node.
