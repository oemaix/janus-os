# ADR-0037 — XHTTP mode and extra

| Field | Value |
|-------|-------|
| Status | Accepted; refines 0035 |
| Date | 2026-12-06 |
| Affects | 03 FR-PRX-002, 04 §4, 07 §2.1, 07 §3.2, 08 §6; refines ADR-0035 |

## Context

An XHTTP share link stores `mode` and `extra`. The modes xray 26
accepts are `auto`, `packet-up`, `stream-up`, and `stream-one`. An
empty mode becomes `auto`. `extra` is a JSON object. xray copies
`mode` and `extra` onto the outbound, then replaces the object's host,
path, and mode from the outer fields. Leaving `mode` unset dials
`auto`, which is a different upload. A string in `extra`, or a mode
outside that list, fails `xray run -test` for the whole file. sing-box
1.14 has no `xhttp` transport (ADR-0033). ADR-0035 fails evaluation
when `transport.mode` is set on a transport that is not `grpc`.

## Decision

xray writes `mode` when it is `auto`, `packet-up`, `stream-up`, or
`stream-one`, and writes `extra` when it is a JSON object. Any other
mode, or an `extra` that is not a JSON object, is omitted from the
xray render, from the labels written with it, and from the probe. A
manual node with that mode or that extra fails evaluation. A mode on
`grpc` stays ADR-0035. A mode on any other transport still fails
evaluation. sing-box still omits every `xhttp` and `splithttp` node
(ADR-0033). The empty-selector rule in ADR-0029 still applies.

## Consequences

A subscription that mixes `stream-up` with a plain node refreshes on
xray. The mode is the one the link published. A bad `extra` does not
take the rest of the file down. sing-box does not gain an `xhttp`
outbound.

## Alternatives considered

Leave the mode unset — rejected. xray then dials `auto`.

Map `xhttp` onto sing-box `http` — rejected. ADR-0033. The handshake
is not that transport.
