# SPDX-License-Identifier: Apache-2.0
# The arm2hpdl download contains NUL. The image build runs this check (T-0195).
pkgs: file:
# T-0198. pkgs.bash is the board's bashInteractive. The check runs here.
pkgs.runCommand (builtins.baseNameOf file) {
  preferLocalBuild = true;
  allowSubstitutes = false;
} ''
  export PATH="${pkgs.buildPackages.bash}/bin:${pkgs.buildPackages.coreutils}/bin:$PATH"
  bash ${./arm2hpdl.sh} ${file}
  cp ${file} "$out"
''
