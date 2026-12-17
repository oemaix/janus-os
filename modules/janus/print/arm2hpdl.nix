# SPDX-License-Identifier: Apache-2.0
# The arm2hpdl download contains NUL. The image build runs this check (T-0195).
pkgs: file:
pkgs.runCommand (builtins.baseNameOf file) {
  preferLocalBuild = true;
  allowSubstitutes = false;
} ''
  ${pkgs.bash}/bin/bash ${./arm2hpdl.sh} ${file}
  cp ${file} "$out"
''
