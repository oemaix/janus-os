#!/bin/sh
# arm2hpdl wraps the model image as a PJL ACL download (T-0195).
# sihpP1005.dl, sihpP1006.dl, and sihpP1505.dl share this 38-byte prefix.
# The file contains NUL. Do not pass it to builtins.readFile.
set -eu
file=$1
got=$(od -An -tx1 -N38 "$file" | tr -d ' \t\n')
want=1b252d31323334355840504a4c20454e544552204c414e47554147453d41434c0d0a00acc0de
if [ "$got" != "$want" ]; then
  echo "firmware.file must be an arm2hpdl PJL ACL download" >&2
  exit 1
fi
