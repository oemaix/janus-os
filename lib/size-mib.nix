# SPDX-License-Identifier: Apache-2.0
# Parse a storage size into whole MiB, rounding a fraction up.
# modules/janus/storage/default.nix and the television slot check share this.
lib: s: let
  m = builtins.match "([0-9]+)(\\.[0-9]+)?([KMGT]i?B?)" s;
  n =
    if m == null
    then null
    else lib.toInt (lib.elemAt m 0);
  frac =
    if m == null || lib.elemAt m 1 == null
    then ""
    else lib.removePrefix "." (lib.elemAt m 1);
  unit =
    if m == null
    then ""
    else lib.elemAt m 2;
  scale =
    if lib.hasPrefix "G" unit
    then 1024
    else if lib.hasPrefix "M" unit
    then 1
    else null;
  denom = lib.foldl' (acc: _: acc * 10) 1 (lib.stringToCharacters frac);
  numer =
    if frac == "" || scale == null
    then 0
    else lib.toInt frac * scale;
  quot = numer / denom;
  extra =
    if frac == "" || scale == null
    then 0
    else if numer == quot * denom
    then quot
    else quot + 1;
in
  if m == null || scale == null
  then throw "janus.storage size '${s}' is not a number of MiB or GiB (for example 256M, 1G, or 2.5G)."
  else n * scale + extra
