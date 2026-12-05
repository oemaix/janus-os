# ADR-0030 — Latency is an HTTPS probe through the node

| Field | Value |
|-------|-------|
| Status | Accepted; refines 0028; the probe resolves the node through the engine bootstrap before the TCP check, as *07* §11.4; a bind failure leaves the stored sample (T-0101) |
| Date | 2026-12-05 |
| Affects | 07 §11.4, 07 §11.5, 07 §11.9; refines ADR-0028 |

## Context

ADR-0028 says a failed latency probe keeps the previous number. *07*
§11.4 stored that number from a TCP connect to the node's server and
port.

A tunnel can accept that handshake and then fail HTTPS. The old sample
stays under `latency.below`, so the failover tier keeps its members.
sing-box and xray probe inside the group they were given. Neither
replaces that tier. sing-box 1.14 keeps dialing the first member after
every probe in the group has failed.

## Decision

The binding text is *07* §11.4. The latency sample is an HTTPS request
through the node to `https://www.gstatic.com/generate_204`. The stored
number is the elapsed time in milliseconds when the status is 2xx. 204
counts. A status outside 2xx, a connect or TLS failure, and a timeout
store the timeout in milliseconds and replace the previous sample. A
TCP connect runs first and skips a server that does not accept TCP. That
handshake is not the stored number.

`urltest` and the xray observatory stay. They move inside a tier that
still has a live member. They do not choose the next failover selector.

The default interval is 25 minutes. The operator sets
`janus.proxy.labels.latency.interval`. `janus proxy probe` samples at
once.

## Consequences

A tier whose members all store the timeout is empty on the next render,
and the next selector in the list is installed. The probe starts a
short-lived engine per node, the same way an `http` label does. A
`below` that is greater than the timeout still matches a failed sample,
because the failure is stored as that timeout.

## Alternatives considered

Wait for sing-box and xray to drop a dead member — rejected. Both engines
probe the group they were given. The failover list was chosen at render
time.

Keep the TCP time and clear it only after several misses — rejected.
One failed HTTPS request is enough to show the tunnel does not carry
the request `latency.below` is standing in for. The previous sample is
what kept the dead tier in place.

Require status 200 — rejected. The probe URL succeeds with 204.
