# ADR-0038 — Ericsson MBM dials before DHCP

| Field | Value |
|-------|-------|
| Status | Accepted; refines 0015; a set SIM PIN is entered before the dial (*10* §4.14). The held ACM tty keeps HUPCL so the last close drops DTR (T-0125). |
| Date | 2026-12-08 |
| Affects | *10* §4.2, *10* §4.14; refines ADR-0015 |

## Context

ADR-0015 keeps ModemManager out of the image. QMI uses `qmicli`. MBIM
uses `mbimcli`. Other Ethernet-mode modules already hold an APN and
answer DHCP.

The Dell DW5550, part number 2XGNJ, is an Ericsson F5521gw. The measured
unit enumerates as `413c:818d`. The data plane is CDC NCM. The command
ports are CDC ACM. The netdev appears before any PDP context exists.
DHCP on that netdev does not open the context. The published sequence
is `AT+CGDCONT`, then `AT*ENAP`, then DHCP.

## Decision

`413c:818d` is an allowlist row, mode `ncm`. Janus sends
`AT+CGDCONT=1,"IP","<apn>"` and `AT*ENAP=1,1` on a CDC ACM port of that
device, then takes DHCP. The connect process holds that port open so
DTR stays asserted. The script probes every `ttyACM` of the device.
`wwan.atPort` names one port instead.

`apn` on this row is letters, digits, `.`, `_`, and `-`. Other `ecm`,
`ncm`, and `rndis` rows still ignore `apn`. QMI and MBIM are unchanged.
There is still no best-effort AT path for an unknown USB ID, and
ModemManager stays out.

## Consequences

* `matched` keeps `USB_ACM` when this row, or `19d1:0001`, is declared.
* `matched` keeps `USB_SERIAL_QUALCOMM` when `05c6:9215` is declared.
  That ID is QMI, not this dial.
* With no SIM, the netdev still appears, `AT*ENAP` fails, and the
  connect unit fails. A SIM inserted later needs that unit started again.
* Closing the ACM port drops the session (T-0121).

## Alternatives considered

* **ModemManager** — one daemon for every modem. ADR-0015 rejected it.
* **Treat the card as generic NCM** — the netdev has no packets until
  `AT*ENAP`. DHCP never finishes.
* **Allowlist the other F5521gw brand IDs** — the measured card is
  `413c:818d`. The other IDs were not read from this unit.
