# ADR-0031 — Transports xray 26 removed

| Field | Value |
|-------|-------|
| Status | Accepted; refines 0029; sing-box `h2` and `h3` are refined by ADR-0032; a QUIC header and key are refined by ADR-0036 |
| Date | 2026-12-06 |
| Affects | 03 FR-PRX-002, 04 §4, 07 §2.1, 07 §11.4, 08 §6; refines ADR-0029 |

## Context

ADR-0029 omits a subscription protocol xray cannot speak, and fails the
render when that omission would send a selector `direct`. A setting the
engine cannot express still fails evaluation. It is not dropped.

xray 26 removed the `http`, `h2`, `h3`, and `quic` transports. One such
node fails `xray run -test` for the VLESS and Trojan nodes beside it,
and the refresh keeps the previous engine file. sing-box 1.14 still
speaks `http` and `quic`. Mapping the removed transports onto xhttp
dials a different protocol than the server publishes.

## Decision

xray omits a subscription node whose transport is `http`, `h2`, `h3`,
or `quic` from that render, from the labels written with it, and from
the probe that runs for that render. The other nodes stay. A manual
node with one of those transports fails evaluation. sing-box renders
them. The empty-selector rule in ADR-0029 still applies.

Websocket, httpupgrade, and xhttp keep the hostname in their `host`
field. gRPC keeps `serviceName` and `authority`. The name is not written
into `headers`.

## Consequences

A mixed subscription refreshes on xray. VLESS over websocket,
httpupgrade, and gRPC stay. `http` and `quic` stay on sing-box.

A subscription that is only those removed transports does not replace a
working xray config with `direct`.

## Alternatives considered

Fail the whole subscription when any node uses a removed transport —
rejected. One `quic` node would block the websocket nodes. That is the
failure ADR-0029 already splits off.

Rewrite `http` and `quic` as xhttp — rejected. The server did not
publish xhttp. The dial would not be the node.
