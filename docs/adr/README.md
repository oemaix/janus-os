# Architecture Decision Records

One file per decision, numbered, never edited after acceptance except to
change status (`Superseded by ADR-xxxx`). Template: `0000-template.md`.
An accepted ADR is the record. It is not copied into *18*.

| ADR | Title | Status |
|-----|-------|--------|
| [0001](0001-nixos-flakes-base.md) | NixOS stable with flakes as the base system | Accepted |
| [0002](0002-image-based-immutable-deployment.md) | Image-based, immutable deployment; no on-device builds | Accepted; groups in the definition are refined by 0028 |
| [0003](0003-one-partition-per-filesystem-f2fs.md) | One partition per file system, f2fs, read-only root and store | Accepted; `erofs` and `squashfs` fail evaluation (D-0035); `machine-id` is the bind from `/var/lib/janus/etc`, and SSH host keys stay on that path (*11* §4.3); the `/etc` overlay is refined by ADR-0039 |
| [0004](0004-networkd-nftables-not-networkmanager.md) | systemd-networkd + nftables instead of NetworkManager | Accepted |
| [0005](0005-janus-option-namespace.md) | Router-style `janus.*` option layer lowering to NixOS | Accepted |
| [0006](0006-engine-abstraction-sing-box-default.md) | Engine-neutral proxy model; sing-box default, Xray optional | Accepted; labels refine the group model (0027); subscription protocols the engine cannot speak are refined by 0029 |
| [0007](0007-ssh-key-only-management.md) | SSH public-key-only management, `janus` CLI, no GUI in 1.0 | Accepted; picking a node is refined by 0027 |
| [0008](0008-janet-for-matchers-and-tooling.md) | Janet for PEG matchers, node normalization and runtime rendering | Accepted; node grouping is refined by 0028 |
| [0009](0009-dnsmasq-dhcp.md) | dnsmasq for DHCP | Accepted |
| [0010](0010-custom-image-builder.md) | Custom image builder until repart can populate f2fs | Accepted |
| [0011](0011-tun-and-tproxy.md) | sing-box TUN, Xray TPROXY | Accepted |
| [0012](0012-impure-subscription-fetch.md) | Impure subscription fetch, optional snapshot hash | Accepted |
| [0013](0013-volatile-journal.md) | Volatile journal | Accepted |
| [0014](0014-sops-nix-age.md) | sops-nix with age for credentials | Accepted; key custody and the single secrets file are refined by 0022 |
| [0015](0015-qmi-mbim-cli.md) | libqmi and libmbim command-line tools | Accepted; the Ericsson MBM row dials before DHCP (0038) |
| [0016](0016-fail-closed.md) | Fail closed when the engine is down | Accepted |
| [0017](0017-hot-overrides-no-onsite-rebuild.md) | Hot overrides; no Nix evaluation on the board | Accepted; refines 0002 |
| [0018](0018-private-config-repo.md) | Private config repo, not a fork per user | Accepted; the `secrets.yaml` sentence is refined by 0022; the release pin is refined by 0024 |
| [0019](0019-dns-inside-the-engine.md) | DNS policy inside the proxy engine | Accepted |
| [0020](0020-keep-janet-not-go.md) | Keep Janet; do not move tooling into Go | Accepted |
| [0021](0021-local-git-multi-host-config.md) | Local git mandatory; one repo, many routers | Accepted; refines 0018. The shared-secret file layout is refined by 0022 |
| [0022](0022-per-host-age-keys.md) | Per-host age keys; the build host encrypts only | Accepted; refines 0014; the secret-file list is refined by 0023 |
| [0023](0023-maintenance-passphrase-sops.md) | Maintenance page passphrase is a per-host sops file | Accepted; refines the secret-file list of 0022 |
| [0024](0024-release-trains.md) | Release trains are branches; versions are tags | Accepted; refines the release pin in 0018 |
| [0025](0025-tun-gvisor-stack.md) | tun runs the gvisor stack | Accepted; refines 0011 |
| [0026](0026-explicit-groups.md) | Explicit groups omit the implicit Auto and subscription groups | Superseded by ADR-0028 |
| [0027](0027-node-labels.md) | The operator configures labels; the engine still receives a group | Accepted; the *13* item has landed; refines 0006; value kinds and failover refined by 0028; the latency probe is refined by 0030 |
| [0028](0028-label-types-and-selectors.md) | Label types, selectors, and region codes | Accepted; the protocol label values are refined by 0029; the latency probe is refined by 0030; an HTTP bind failure leaves the mark (T-0101) |
| [0029](0029-subscription-protocols-the-engine-cannot-speak.md) | Subscription protocols the engine cannot speak | Accepted; refines 0006 and 0028; transports xray 26 removed are refined by 0031 |
| [0030](0030-latency-is-an-https-probe.md) | Latency is an HTTPS probe through the node | Accepted; refines 0028; the probe resolves the node through the engine bootstrap before the TCP check, as *07* §11.4; a bind failure leaves the stored sample (T-0101) |
| [0031](0031-xray-removed-transports.md) | Transports xray 26 removed | Accepted; refines 0029; sing-box `h2` and `h3` are refined by 0032; a QUIC header and key are refined by 0036 |
| [0032](0032-sing-box-h2-and-h3.md) | sing-box renders h2 as http and omits h3 | Accepted; refines 0031; other transports sing-box 1.14 cannot speak are refined by 0033 |
| [0033](0033-sing-box-transport-whitelist.md) | sing-box transport whitelist | Accepted; refines 0032; mKCP header and seed are refined by 0034 |
| [0034](0034-xray-removed-mkcp-header-and-seed.md) | xray 26 removed mKCP header and seed | Accepted; refines 0033; gRPC multi mode is refined by 0035 |
| [0035](0035-grpc-multi-mode.md) | gRPC multi mode | Accepted; refines 0034; XHTTP mode and extra are refined by 0037 |
| [0036](0036-sing-box-quic-header-and-key.md) | sing-box has no QUIC header or key | Accepted; refines 0031 |
| [0037](0037-xhttp-mode-and-extra.md) | XHTTP mode and extra | Accepted; refines 0035 |
| [0038](0038-ericsson-mbm-dial.md) | Ericsson MBM dials before DHCP | Accepted; refines 0015; a set SIM PIN is entered before the dial (*10* §4.14). The held ACM tty keeps HUPCL so the last close drops DTR (T-0125). |
| [0039](0039-etc-overlay-immutable.md) | `/etc` overlay has no writable upper | Accepted; refines 0003 |
