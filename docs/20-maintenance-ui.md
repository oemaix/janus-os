# 20 — Maintenance page

| Field | Value |
|-------|-------|
| Status | Draft |
| Version | 0.9.3 |
| Last updated | 2026-12-05 |

The maintenance page is the browser surface deferred by ADR-0007 and
bounded by FR-ACC-005 and D-0012. It calls the `janus` commands in *14*.
It does not replace SSH, and it does not edit `configuration.nix`.

1.0 ships without this page. An image includes it only when
`janus.access.web.enable` is set.

## 1. Build switch and runtime switch

| Option | Type | Default | Meaning |
|--------|------|---------|---------|
| `janus.access.web.enable` | bool | `false` | Include the page, the listener, and the firewall hole in the image. |
| `janus.access.web.port` | int | `8443` | TLS port. |
| `janus.access.web.zones` | list | `["lan" "mgmt"]` | Zones that may open the port. |
| `janus.access.web.passphraseSecret` | str | — | sops secret name. One line in `secrets/web/<host>.yaml`, encrypted to that host (ADR-0023). |
| `janus.access.web.passphraseFile` | path | — | File from `janus secrets put`. |

When `enable` is true, exactly one of `passphraseSecret` and
`passphraseFile` is set. Evaluation fails when neither is set, when
both are set, and when `passphraseSecret` has no `sops.secrets.<name>.sopsFile`.
Evaluation fails when `zones` contains `wan`. `guest` and `iot` are
reached only when the list names them.

The option is the image. A second switch is the running listener, the
same shape as `janus audit` (D-0018).

| Command | Effect |
|---------|--------|
| `janus web start` | Remove `/var/lib/janus/web/paused` and start the listener. Exit `2` when this image was built with `enable = false`. |
| `janus web stop` | Create that file and stop the listener. The option stays set. |
| `janus web status` | Listening or stopped, port, zones, certificate fingerprint. |
| `janus web fingerprint` | SHA-256 of the certificate, one line. Exit `2` when the page is not in the image. |

A missing paused file means listen. The first boot of an image that
includes the page listens. `janus web stop` survives reboot because the
file is on the state partition. Stopping the listener does not remove
the passphrase or the certificate. The CLI keeps working while the
listener is stopped.

`janus web start` with a missing or empty passphrase file exits `1` and
does not listen. When the passphrase is a sops secret, that command
starts `janus-web-secret` first. That oneshot waits for
`sops-install-secrets` and requires a non-empty file. If the oneshot
fails, the command says the passphrase secret could not be installed
and exits `1`. A path under `/run/secrets` without that unit starts
`sops-install-secrets` itself and uses the same sentence when that unit
fails. The missing-or-empty sentence is the file check after the install
has finished. The page service waits for the oneshot. The service
condition is the same file check, so boot does not restart the unit
after the file is still empty.

## 2. Listener

Two processes, one service pair.

| Process | Role |
|---------|------|
| `stunnel` | TLS on `web.port`, IPv4 and IPv6. Forwards cleartext HTTP to the socket below. |
| `janus-web` | Janet program `janet/web.janet`. HTTP/1.1 on `/run/janus-web/http.sock`, mode `0660`. |

`janus-web` is the page. stunnel is the TLS boundary. The image does not
gain nginx, Caddy, or lighttpd for this feature. Janet is the tooling
language (ADR-0008, ADR-0020). The page does not implement TLS itself.

Nothing accepts plaintext HTTP. There is no redirect from port 80.

The firewall accepts `web.port` on `web.zones` and drops it on every
other interface, the same confinement as the Prometheus port (*06*).

The certificate is created on first start when it is absent:
`/var/lib/janus/web/cert.pem` and `key.pem`. The directory is mode
`0751`, owner `root`, group `janus-web-tls`, so the page user can walk
in and read the certificate. The certificate is mode `0644`. The key is
mode `0640` and readable by group `janus-web-tls` only. `/var/lib/janus`
stays mode `0755` so that directory remains reachable. The certificate
is self-signed. The subject is the hostname. Subject alternative names
are the hostname and each configured LAN address. The certificate is
not in the Nix store. There is no ACME client.

The operator compares the fingerprint on the login box with
`janus web fingerprint` over SSH before typing the passphrase.

The service user is `janus-web`. It is not root. It may run only the
`janus --json` argument lists in §6, through the scoped sudo policy in
*11* §4.1. Request bodies are not logged. The log line is method, path,
and status.

## 3. Login

SSH stays public-key only (ADR-0007). The page passphrase is a different
secret from `janus.access.ssh.rootPasswordFile`. Setting the page does
not enable SSH password authentication.

The browser has no SSH key, so the key is not the page login. A person
who still has the key and has lost the passphrase runs `janus-build
secret set secrets/web/<host>.yaml`, commits, and deploys. `janus secrets
put` remains when the new passphrase must not enter git; that path is
`passphraseFile`. Losing both the key and the passphrase means a new
image, the same outcome as losing the key.

The login box has the hostname, the certificate fingerprint, and one
row action: the field `passphrase` with `enter` at the end of that row.
There is no username and no second factor. The row rules are §7.4. The
patterns are §7.5.

A matching passphrase sets a cookie:

| Attribute | Value |
|-----------|-------|
| Name | `janus_session` |
| Flags | `HttpOnly`, `Secure`, `SameSite=Strict`, `Path=/` |
| Idle | 12 hours, sliding |

The token is 32 random bytes. The server stores only its SHA-256, under
`/run/janus-web/sessions`. Reboot clears sessions. At most eight sessions
exist; a ninth drops the oldest.

Five failed attempts close login for 60 seconds for every client. The
counter is global. A failed login shows `rejected`. During the lockout
it shows `closed`. Both words follow the page language (§7).

A mutation requires the cookie and the header `X-Janus: 1`. The page
script sends that header. GET reads require the cookie.

## 4. Sections

One column of three bands (§7.4). The middle band is a fixed row of
section names. A section is omitted when its subject is absent (proxy
disabled, no LAN, no Wi-Fi AP, no audit in the image). The order does
not change. Where each action sits is §7.5.

| Section | Contents | Actions |
|---------|----------|---------|
| `status` | The keys of `janus --json status`. That object is still the flat counter (`wans`, `leases`, `var`, and `power` when a reading exists), so those keys are the rows. When `wans` is an array, one row per WAN is the name, `up` or `down`, and the address. When `lans` is an array, one row per LAN is the name and the lease count. Engine, one row per node, refresh, geo, drift, and state are drawn when the payload has them. The text command's WAN lines are not this section (*14* §2, *13*) | none |
| `tunnel` | Each node's labels and a mark on the node the engine picked, plus subscription names | `refresh` every subscription, `geo`, `probe`, `refresh` one subscription |
| `network` | One typed WAN name, LAN names from the image | `show` and `restart` that WAN. `leases` for one LAN. |
| `bluetooth` | Paired speakers when `janus.audio.playback.output` is `bluetooth`, and nearby speakers after `discover` | `discover`. `pair` on a nearby row or on a typed address. Optional `code`. `connect`, `disconnect`, and `remove` on a paired device. Omitted when Bluetooth playback is not configured. The speech routes are not on this page (D-0062). |
| `overrides` | Allowlist rows in §5 | `set`, `unset` |
| `monitoring` | `janus traffic`, `janus dns stats`, and one audit line from `janus audit status` when that feature is in the image | `traffic`, `daily`, `monthly`, and `top` when the scope is `per-host`. `stats`, `check`, `flush`. `query` for one name. |
| `system` | `janus version --components` | `reboot` |

The `status` and `tunnel` sections show labels and the node the engine
picked. They do not present a group.

`status` refreshes every 10 seconds while it is the open section and the
browser tab is visible. Tunnel, bluetooth, overrides, monitoring, and
system load on entry and again after an action. Network draws its rows
from the image facts. `show`, `restart`, and `leases` write the report
when pressed.

`janus traffic top` is requested only when `janus.monitoring.scope` is
`per-host`. Otherwise the monitoring section shows the scope and no top
table.

The audit line is `yes` or `no`, the path, the size, and `oldest` when
that status has one. The page does not
export the log and does not start or stop recording.

An action shows the catalog word `running`, then `ok` or the CLI error
text. `running` and `ok` follow the page language. The CLI error text
does not. There is no progress graphic.

A successful body that is empty, the word `ok`, or an object whose only
key is `ok` and whose value is true, is an acknowledgement. The result
line shows the catalog word. The section does not print the body.
Any other successful body is a report. The section `pre` shows a string
as the CLI wrote it, and shows other JSON indented. A document the
section already draws as rows is not printed again. Opening a section
does not write `ok`.

`reboot` asks for the Latin word `reboot` in a field, in every language.
Any other text does nothing. The page has no factory reset, no backup,
no restore, and no secret install.

## 5. Hot overrides

The allowlist is *14* §3. The page refuses every other key and names the
rebuild, the same refusal as the CLI.

| Key | What the page shows | How a new value is sent |
|-----|---------------------|-------------------------|
| `proxy.subscriptions.<existing>.url` | The subscription name, and `image` or `override`. The URL is a secret and is not shown. | stdin of `janus override set`. Not an argument. |
| `network.lans.<existing>.dhcp.staticLeases.<host>` | Hostname, LAN name, MAC, and address. These are not secrets. | `janus override set` with `--mac` and `--ip` |
| `network.wifi.<existing>.passphrase` | The AP name, and `image` or `override`. The passphrase is not shown. | stdin of `janus override set`. Not an argument. |

`unset` removes that override. A secret field is write-only. The
response does not contain the value. The process list does not contain
it.

## 6. Routes

The HTML is one file from the Nix store: `GET /` and `GET /login`. No
other static path exists. The file embeds its script and its style.
Nothing is fetched from the network. There is no package registry and no
web font. The login document carries the hostname and the certificate
fingerprint. Subscription names, LAN addresses, Wi-Fi names, and the
other image facts are `GET /api/meta`, which requires the session cookie
and runs no `janus` command.

Every API path runs one fixed argument list. The server does not build a
shell command. Names and keys are checked against the allowlist shapes
before exec; the CLI checks again.

| Request | Command |
|---------|---------|
| `GET /api/meta` | No command. Image facts other than the login fingerprint. |
| `GET /api/status` | `janus --json status` |
| `GET /api/proxy/nodes` | `janus --json proxy nodes` |
| `POST /api/proxy/refresh` | `janus --json proxy refresh [name]` |
| `POST /api/proxy/geodata/refresh` | `janus --json proxy geodata refresh` |
| `POST /api/proxy/probe` | `janus --json proxy probe` |
| `POST /api/wan/restart` | `janus --json wan restart <name>` |
| `GET /api/wan/show` | `janus --json wan show <name>` |
| `GET /api/lan/leases` | `janus --json lan leases [lan]` |
| `GET /api/traffic` | `janus --json traffic [iface] [--daily\|--monthly]` |
| `GET /api/traffic/top` | `janus --json traffic top` |
| `POST /api/dns/query` | `janus --json dns query <name>` |
| `POST /api/dns/flush` | `janus --json dns flush` |
| `GET /api/dns/stats` | `janus --json dns stats` |
| `POST /api/dns/check` | `janus --json dns check` |
| `GET /api/override` | `janus --json override show` |
| `POST /api/override` | `janus --json override set …` |
| `POST /api/override/unset` | `janus --json override unset <key>` |
| `GET /api/version` | `janus --json version --components` |
| `POST /api/reboot` | `janus reboot`, and only when the body confirm field is `reboot` |
| `GET /api/audit` | `janus --json audit status` |
| `GET /api/bluetooth` | `janus --json bluetooth list` |
| `POST /api/bluetooth/discover` | `janus --json bluetooth discover` |
| `POST /api/bluetooth/pair` | `janus --json bluetooth pair <address>`, with the optional code on stdin |
| `POST /api/bluetooth/connect` | `janus --json bluetooth connect <address>` |
| `POST /api/bluetooth/disconnect` | `janus --json bluetooth disconnect <address>` |
| `POST /api/bluetooth/remove` | `janus --json bluetooth remove <address>` |

Exit `0` is HTTP 200 and the CLI JSON. Exit `2` is HTTP 400. Exit `1` is
HTTP 409. Both error bodies are `{ "exit", "message" }` with the CLI
text. A missing session is HTTP 401. Any other path is HTTP 404.

`POST /login` takes the field `passphrase`. Success redirects to `/`.

## 7. Appearance

One column. One console. Light and dark share the geometry. Rectangles
have no radius, no shadow, no gradient, and no icon. The page loads no
webfont and no face from the router. The browser supplies the stack.

### 7.1 Palette

`bg` is the page. `raised` is the fill of a field. `fg` is text.
`line` is the rule under a section name and the rule under a field.
`frame` stays in the palette and is not painted. `inverse-bg` and
`inverse-fg` are the current choice.

| Token | Dark | Light |
|-------|------|-------|
| `bg` | `#002b36` | `#fdf6e3` |
| `raised` | `#073642` | `#eee8d5` |
| `fg` | `#93a1a1` | `#586e75` |
| `line` | `#586e75` | `#93a1a1` |
| `frame` | `#93a1a1` | `#586e75` |
| `inverse-bg` | `#eee8d5` | `#586e75` |
| `inverse-fg` | `#002b36` | `#fdf6e3` |

Accents are text and the focus ring. Each accent has one hex for the
dark canvas and one for the light canvas, so a 15px word stays readable
on `bg`. Orange, magenta, and violet are reserved. The page does not use
them.

| Token | Dark | Light | Use |
|-------|------|-------|-----|
| `blue` | `#3b94d2` | `#0674c2` | Hostname, focus ring |
| `cyan` | `#2aa198` | `#217d76` | Certificate fingerprint |
| `green` | `#859900` | `#687800` | `ok`, `up` |
| `yellow` | `#b58900` | `#8f6c00` | `running` |
| `red` | `#f9514e` | `#d5302d` | `alarm`, `down`, `rejected`, `closed`, `failed`, the reboot control |
| `orange` | `#e76630` | `#c44915` | Reserved |
| `magenta` | `#ec549d` | `#cb347d` | Reserved |
| `violet` | `#7e84e6` | `#4f55c4` | Reserved |

Space separates regions. The page does not paint a frame around the
bar, the strip, a section, or a row. Segments that share an edge are
split by a 1px `line` rule.

The open section and the selected node are `inverse-bg` with
`inverse-fg`, and they have no border. Theme and language are text on
`bg`. A `/` separates the words in each group. The slash is `line`,
with `0.15em` on each side, so a group stays one compact cluster. The
current word has a 1px `fg` rule under it, and no fill. A resting
choice is text on `bg`.
An action is text on `bg`. Neither has a fill or a border.

A field is `raised` with a 1px `line` frame. A placeholder, when one
is shown, is `line`, so it is not read as a stored value.

A healthy bar shows `ok` in `green`. A fault shows `alarm` in `red`.
The status section does not take a red frame. Focus is 2px `blue`,
square to the control, with no offset and no glow. A resting control
under the pointer turns `blue`. An inverse control keeps `inverse-fg`.
The reboot control stays `red`.

`up` and `active` are `green`. `down` and `inactive` are `red`.
`running` is `yellow`. The reboot
control is `red` text on `bg`, with no frame. A hostname value is
`blue`. The fingerprint is `cyan`. Every other value is `fg`.

### 7.2 Type

English and Russian use the mono stack. Persian chrome uses the Arabic
stack, because a mono face does not join Arabic letters. Chinese chrome
uses the CJK stack. Weight and size are a scale.

| Stack | Faces |
|-------|-------|
| Mono | `ui-monospace, "Cascadia Mono", "DejaVu Sans Mono", "Liberation Mono", "Noto Sans Mono", monospace` |
| Arabic | `"Noto Naskh Arabic", "Noto Sans Arabic", "DejaVu Sans", sans-serif` |
| CJK | `"Noto Sans CJK SC", "Noto Sans SC", "Source Han Sans SC", sans-serif` |

The mono stack sets `font-variant-ligatures: none`. Letter-spacing on
the wordmark is `0.06em`, and on a box heading `0.04em`. The Arabic
stack and the Chinese stack use `0`. Letter-spacing on joined Arabic
letters is a bug.

| Role | Size | Weight | Line height |
|------|------|--------|-------------|
| Wordmark `janus` | 16px | 700 | 1.2 |
| Controls | 14px | 400 | 1.2 |
| Box heading | 12px | 700 | 1.2 |
| Rows | 15px | 400 | 1.45 |
| Fingerprint and `pre` | 13px | 400 | 1.4 |

The mono faces in the stack have two weights, regular and bold. The
page uses `400` and `700`. It does not ask for a weight those faces
cannot draw.

These stay on the mono stack in Persian and Chinese too, and they stay left to
right: the wordmark, a hostname, a fingerprint, an address, a MAC, a
key, a node name, an interface name, a strategy name, a typed field, and
CLI error text.

### 7.3 Case

Latin chrome is lowercase, the same words as the CLI. Russian chrome is
lowercase. Persian and Chinese have no case.

A hostname is not chrome. The page prints the spelling from the
configuration or from the lease, including its letters' case. `potato`
stays `potato`. The page does not print `POTATO` or `Potato`. The label
is the catalog word `host`. The value is `blue` and mono. The same rule
covers the router hostname, a static-lease host, and a DHCP hostname.
The page does not list the fleet. `janus-build fleet` stays on the build
host.

`wan`, `lan`, `mac`, `ip`, and `dns` stay Latin tokens in every language.
Digits are Western `0-9`. The page does not substitute Eastern digits.

### 7.4 Bands and rows

The signed-in page is three bands in one column. A band does not share
a line with another band.

| Band | What it holds |
|------|----------------|
| Bar | The wordmark, the alarm word, the theme choice, the language choice. |
| Strip | The section choice. Exactly one section is open. An omitted section is not drawn. |
| Box | The open section. Its first line is the section name. |

The result line sits between the strip and the box. It is empty until an
action. The pressed control shows `running` until the action returns,
then its own label again. The result line is where `ok` or the CLI error
text stays. The CLI error text is not translated (§7.7).

The column is at most `88ch`, centered, with `16px` padding. Text
aligns to the start. The page does not justify. `16px` separates the bar
from the strip. `12px` separates the strip from the result line, and the
result line from the section. The section has no frame and no extra
padding. Its name has one `line` rule under it. A row has no rule. A
row's block padding is `6px`. The wider measure keeps a label, a value,
and a three-word action on one line.

The bar is one line. The wordmark and the alarm word are one cluster,
`12px` apart. At least `40px` separates that cluster from the theme
word and the language word. `16px` separates those two words. When
the line does not fit, the two words wrap together onto the next line
of the bar, at the end edge. The strip
stays the band below. The strip is as wide as its
controls. It does not draw an empty segment past the last one.

A row has three tracks. The label track is `12rem`. The value track
takes the rest. The action track is as wide as the widest row action in
that box, and a shorter row action stretches to that width. The gap is
`16px`. Below `48rem` the row is one track: label, then value, then
action. The section strip drops the hairline and separates whole
controls with space, so a wrapped line does not open with a rule.

A catalog label is one short word and stays on one line. A data name used
as a label wraps inside the label track when it is wider than that track.
A strip control does not break; the strip wraps by whole control. A value
may wrap. A plain token wider than its track breaks at a hyphen first, and
anywhere only when it still does not fit. Hyphenation is off.

A read-only value may contain a catalog word and a datum. That is one
value, not a second field. On a status row, `node` and the node name are
one value.

The fingerprint is the SHA-256 line from `janus web fingerprint`: hex
pairs separated by colons. The page groups eight pairs, then inserts a
wrap opportunity, then the next eight, and so on. That opportunity is
not a character. A selection copies the same line as the command. A
normal column holds two groups on a line, so the fingerprint is two
lines. A narrow column holds one group on a line.

An address that contains colons wraps after a colon. The colon stays.

A `pre` block spans all three tracks, keeps its spaces, and wraps
(`white-space: pre-wrap`). It holds a report (§4). An empty `pre` is
not drawn.

Keyboard order is the document order: the bar, the strip, then the open
box from top to bottom.

### 7.5 Controls

Inverse means the current section or the current node. It does not mark
the last press, and it does not mark the theme or the language. An
action button returns to a resting control when the action returns.

Every control is one of these patterns.

| Pattern | Shape | Rule |
|---------|-------|------|
| Choice | Segments that share edges. One segment is inverse. | The strip, a member list, and a short list of names in a field. A choice is not a native menu. Theme and language are not this pattern. |
| Read-only row | Label, then a value across the value track and the action track. | No button. |
| Row action | Label, one field in the value track, one action in the action track. | The action applies to that field. The action is one button, or one segmented group of buttons that all apply to that same field. A field that a section action reads leaves the action track empty. |
| Pair | Two or more rows. The action is only on the last. Earlier rows leave the action track empty. | The action applies to every field in the pair. The fields still share a width. An empty required field does nothing. |
| Section action | Buttons at the start of the box, under the heading and before the rows. | No field of their own. Buttons that share a subject share edges. None stays inverse. |
| Secret | A read-only row, then a row action. | The read-only value is `image` or `override`. The field is write-only and starts empty. The page never shows the stored value. Both rows use the same name as the label. |
| Danger | A row action in red text, then a hint. | No frame. The hint is the next row: an empty label, and the hint in the value track. The button does nothing until the field is the required word. |

A choice with no entries is omitted, and so is its row. A group with no
members keeps its head and `test`, and draws no member choice.

| Place | Pattern |
|-------|---------|
| Login | Read-only `host`. Read-only `fingerprint`. Row action `passphrase` with `enter`. There is no strip. The result line sits under the passphrase row. `rejected` and `closed` use it. |
| `status` | Read-only rows for the keys in the status payload. `wans` and `lans` as arrays are one row each, as in §4. A flat `wans` count is one row whose value is that count. Then `engine`, `refresh`, `geo`, `drift`, `state`, and `power` when the payload has them. One row per node when the payload has nodes: label `node` and the name, value the node's labels. The picked name is inverse. A label is the key, one space, the value, then two spaces before the next key. There is no asterisk and no equals sign. |
| `tunnel` | Section actions `refresh`, `geo`, and `probe`, sharing edges, at the start under the heading. `refresh` here has no field and refreshes every subscription. Each node is a read-only row. The label is the node name, inverse when the engine picked it. The value is that node's labels, drawn as on `status`. One row action `subscription`: the field is a choice of names, the action is `refresh` for that name only. The same catalog word as the section action. The place is the difference. No subscription omits that row. |
| `network` | Row action `wan`. The field is the typed name. The action is the segmented pair `show` and `restart`. Row action `lan`. The field is a choice of LAN names from the image facts. The action is `leases`. No LAN omits that row. |
| `bluetooth` | Section action `discover`. One row per nearby speaker: the label is the name, or the address when the name is empty, the value is the address, and the action is `pair` when it is not already paired. The `code` field has no button of its own. Every `pair` in the section reads it. Empty is Just Works. A code that is not 1 to 16 letters or digits is rejected. Row action `address` with `pair`. An address that is not six hex bytes does nothing. Then one row per paired speaker. The label is the name, or the address when the name is empty. The value is `paired`, `connected`, `trusted`, and `last` for the flags that are set. The action is the segmented group `connect`, `disconnect`, `remove`. |
| `overrides` | Each subscription and each Wi-Fi AP is a secret. When the state is `override`, `unset` shares an edge with `set`. A listed lease is a row: the label is the host, the value is the LAN name, the MAC, and the address, and the action is `unset`. A new lease is one pair under the `lease` row: the LAN choice, then `host`, `mac`, and `ip` indented beneath it, with `set` only on the `ip` row. Those three rows are not peers of the listed leases or of `unset`. An empty host, MAC, or address does nothing. Row action `unset`: the field is a key that is not already listed. |
| `monitoring` | Read-only `scope`. The `iface` row is a field and no action. An empty field means every interface. Section actions `traffic`, `daily`, and `monthly` share edges and use that field. `top` joins that group only when the scope is `per-host`. A second group, sharing edges among itself: `stats`, `check`, `flush`. Row action `name` with `query`. Read-only `audit` when that feature is in the image. |
| `system` | The version is a `pre` block. Danger: label `reboot`, the confirmation field, the red `reboot` button. The hint row is `reboot-hint`. The button runs only when the field is the Latin word `reboot`. A successful reboot writes `ok` on the result line and leaves the version where it is. |

### 7.6 Direction, theme, and language

`en`, `ru`, and `zh` set `dir="ltr"`. `fa` sets `dir="rtl"` and `lang="fa"`.
Spacing and alignment use logical properties (`padding-inline`,
`text-align: start`, `margin-inline`). The column stays centered. Text
inside it aligns to the start, which is the right edge in Persian. The
section order in the document does not change, so `status` is the first
control at that edge.

A value is a bidi isolate. Identifiers, addresses, the fingerprint, and
typed fields are `dir="ltr"` inside that isolate, so an address does not
reverse. The passphrase field and the reboot field are left to right.

The first visit follows `prefers-color-scheme`. The theme list is
`light` then `dark`, stored in the browser under `janus-theme`. The
language list is `en`, `ru`, `fa`, `zh`, in that order, stored under
`janus-lang`. The drawn labels are `eng`, `рус`, `فارسی`, and `简中`, in every
page language. The first visit walks `navigator.languages` and takes
the first match. `en`, `ru`, and `fa` match their primary tag. `zh`,
`zh-Hans`, `zh-CN`, and `zh-SG` match `zh`. `zh-Hant`, `zh-TW`, `zh-HK`,
and `zh-MO` do not match. No match is `en`. The language does not follow
`janus.system.region`. The router stores neither choice, and neither
choice takes a rebuild.

The bar shows the current theme word and the current language word.
Each has the `fg` rule under it, and each is at least 24px tall.
Activating a word draws its list under that word: the same words,
stacked, in a `line` frame, on `bg`. The current row is inverse.
Activating a row applies it and closes the list. A press outside the
list, or Escape, closes it without a change. The list is not a native
menu. `16px` separates the two words. At least `40px` separates them
from the wordmark and the alarm word.

### 7.7 Strings

The catalog is the whole visible vocabulary. A visible word that is not
a key below, and is not data, is a bug. Data is not translated:
hostnames, node names, interface names, group names, subscription names,
Wi-Fi names, WAN names, LAN names, zone names, addresses, and a CLI
`message` longer than one catalog word. A group named `proxy` stays
`proxy`. A node named `direct` stays `direct`. A WAN named `backup`
stays `backup`.

A strategy type is not a name. The page maps `Selector`, `URLTest`,
`Fallback`, and `LoadBalance` to `selector`, `url-test`, `fallback`,
and `load-balance`. A scope value is the enum `counters`, `per-host`,
or `flows`. Engine health is `active` or `inactive`. Drift is `yes` or
`no`. `engine`, `drift`, `state`, and `power` are labels.

The page maps a value that is exactly one catalog key through the
catalog. `true` is `yes`. `false` is `no`. Any longer message is shown
as the CLI wrote it, in mono, left to right.

The wordmark `janus` is Latin in every language. The confirmation the
reboot field accepts is the Latin word `reboot`. The label and the hint
are translated. The button shows the catalog word. `select` is not a
drawn label. A member button shows the node name.

| Key | English | Russian | Persian | Chinese |
|-----|---------|---------|---------|---------|
| `light` | light | светлая | روشن | 浅色 |
| `dark` | dark | тёмная | تیره | 深色 |
| `host` | host | хост | میزبان | 主机 |
| `fingerprint` | fingerprint | отпечаток | اثرانگشت | 指纹 |
| `passphrase` | passphrase | пароль | گذرواژه | 口令 |
| `enter` | enter | войти | ورود | 进入 |
| `rejected` | rejected | отказано | رد شد | 拒绝 |
| `closed` | closed | закрыто | بسته | 锁定 |
| `status` | status | состояние | وضعیت | 状态 |
| `tunnel` | tunnel | туннель | تونل | 隧道 |
| `network` | network | сеть | شبکه | 网络 |
| `overrides` | overrides | переопределения | بازنویسی | 覆盖 |
| `monitoring` | monitoring | мониторинг | پایش | 监测 |
| `system` | system | система | سیستم | 系统 |
| `refresh` | refresh | обновить | تازه‌سازی | 刷新 |
| `geo` | geo | гео | ژئو | 地理 |
| `probe` | probe | проба | آزمایش | 探测 |
| `subscription` | subscription | подписка | اشتراک | 订阅 |
| `group` | group | группа | گروه | 分组 |
| `node` | node | узел | گره | 节点 |
| `select` | select | выбрать | انتخاب | 选择 |
| `test` | test | тест | آزمون | 测试 |
| `show` | show | показать | نمایش | 显示 |
| `restart` | restart | перезапустить | شروع دوباره | 重启 |
| `leases` | leases | аренды | اجاره‌ها | 租约 |
| `lease` | lease | аренда | اجاره | 租约 |
| `set` | set | задать | ثبت | 设置 |
| `unset` | unset | снять | برداشتن | 取消 |
| `scope` | scope | охват | دامنه | 范围 |
| `iface` | iface | интерфейс | رابط | 接口 |
| `traffic` | traffic | трафик | ترافیک | 流量 |
| `daily` | daily | сутки | روزانه | 每日 |
| `monthly` | monthly | месяц | ماهانه | 每月 |
| `top` | top | топ | برترین | 排行 |
| `stats` | stats | статистика | آمار | 统计 |
| `check` | check | проверить | بررسی | 检查 |
| `flush` | flush | сбросить | تخلیه | 清空 |
| `name` | name | имя | نام | 名称 |
| `query` | query | запрос | پرس‌وجو | 查询 |
| `audit` | audit | аудит | بازبینی | 审计 |
| `reboot` | reboot | перезагрузка | راه‌اندازی دوباره | 重新启动 |
| `reboot-hint` | type reboot | введите reboot | کلمه reboot را بنویسید | 输入 reboot |
| `ok` | ok | ок | سالم | 正常 |
| `alarm` | alarm | сбой | هشدار | 告警 |
| `up` | up | вкл | وصل | 在线 |
| `down` | down | выкл | قطع | 离线 |
| `running` | running | идёт | در حال اجرا | 进行中 |
| `failed` | failed | ошибка | ناموفق | 失败 |
| `image` | image | образ | تصویر | 镜像 |
| `override` | override | замена | بازنویسی | 已覆盖 |
| `engine` | engine | движок | موتور | 引擎 |
| `drift` | drift | расхождение | ناسازگاری | 偏离 |
| `state` | state | раздел | بخش | 分区 |
| `power` | power | питание | توان | 电源 |
| `active` | active | активен | فعال | 运行 |
| `inactive` | inactive | неактивен | غیرفعال | 停止 |
| `yes` | yes | да | بله | 是 |
| `no` | no | нет | خیر | 否 |
| `selector` | selector | выбор | گزینش | 选择 |
| `url-test` | url-test | проверка | آزمون نشانی | 测速 |
| `fallback` | fallback | запасной | پشتیبان | 回退 |
| `load-balance` | load-balance | баланс | توازن | 均衡 |
| `counters` | counters | счётчики | شمارنده‌ها | 计数 |
| `per-host` | per-host | по узлам | به‌ازای میزبان | 按主机 |
| `flows` | flows | потоки | جریان‌ها | 流 |
| `oldest` | oldest | старейшая | کهنه‌ترین | 最早 |
| `script` | this page needs the browser script | этой странице нужен сценарий браузера | این صفحه به اسکریپت مرورگر نیاز دارد | 此页面需要浏览器脚本 |

### 7.8 Picture

Brackets are the inverse control. The bar shows the current theme word
and the current language word, with the rule under each. A field is
drawn as dots. `potato` is `blue`. The fingerprint is `cyan`. On the signed-in bar, `ok` is
`green`. `enter` is a resting row action, on the passphrase row. The
marks around a picture are the column. The page does not paint that
frame, and it does not paint a rule on each row.

```
+------------------------------------------------------------------+
| janus                                          dark   eng        |
+------------------------------------------------------------------+
| host              potato                                         |
| fingerprint       AA:BB:CC:DD:EE:FF:00:11                        |
|                   22:33:44:55:66:77:88:99                        |
| passphrase        ..............                       enter     |
+------------------------------------------------------------------+
```

```
+------------------------------------------------------------------+
| janus   ok                                     dark   eng        |
+------------------------------------------------------------------+
| [status]  tunnel  network  overrides  monitoring  system         |
+------------------------------------------------------------------+
| status                                                           |
|------------------------------------------------------------------|
| wan main          up        203.0.113.10                         |
| lan home          leases    4                                    |
| engine            active                                         |
| node [Tokyo]      latency 42  protocol vless  region jp          |
| node Osaka        latency 88  protocol vmess  region jp          |
| refresh           ok                                             |
| geo               ok                                             |
| drift             no                                             |
| state             12%                                            |
+------------------------------------------------------------------+
```

`node` and the node name share the label track. `[Tokyo]` is the picked
name. The tunnel box puts section actions at the start. They are not
inverse. `[Tokyo]` is the node the engine picked. `[vendor]` is the
current subscription name. `refresh` on that row is the one-name
action, not the section action.

```
+------------------------------------------------------------------+
| tunnel                                                           |
|------------------------------------------------------------------|
| refresh | geo | probe                                            |
|------------------------------------------------------------------|
| [Tokyo]           latency 42  protocol vless  region jp          |
| Osaka             latency 88  protocol vmess  region jp          |
| subscription      [vendor] | backup                   refresh    |
+------------------------------------------------------------------+
```

In Persian the text of the same centered column starts on the right.
`potato`, the fingerprint, and `203.0.113.10` stay left to right.

## 8. Out of scope

* A general configuration GUI. New subscriptions, LANs, port forwards,
  routing rules, firewall, board, and engine stay a rebuild.
* Factory reset, backup, restore, age-key install, `override show
  --secrets`, audit export, and `janus logs -f`.
* Stopping the listener from the page. That switch is `janus web stop`
  over SSH.
* A rounded corner, a shadow, a gradient, a webfont, an icon, or a script
  loaded from another host.
* A meaning for `orange`, `magenta`, or `violet`. Those tokens stay reserved.
* A fleet list on this page, and a theme or a language stored on the router.
* A phone layout with different sections.
