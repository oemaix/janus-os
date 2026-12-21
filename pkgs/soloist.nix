# SPDX-License-Identifier: Apache-2.0
# Spotify Soloist. src is a flake input, one archive per architecture.
# The narHash lives in flake.lock. nix flake update moves it (T-0010).
# The binary dlopens PipeWire and Pulse later. autoPatchelf only rewrites
# libraries already in NEEDED, so the wrapper names those directories
# (T-0233). Soloist enables native PipeWire only when client.conf is in
# PIPEWIRE_CONFIG_DIR, /usr/share/pipewire, or /etc/pipewire. NixOS
# leaves those standard paths empty, so the wrapper names the package
# directory (T-0240).
{
  lib,
  stdenv,
  autoPatchelfHook,
  makeWrapper,
  pipewire,
  libpulseaudio,
  src,
}: let
  notes = builtins.readFile "${src}/CHANGELOG.md";
  release = lib.findFirst (line: lib.hasPrefix "## Release v" line) null (lib.splitString "\n" notes);
  version =
    if release == null
    then throw "The Soloist archive has no '## Release v' line in CHANGELOG.md."
    else lib.removePrefix "## Release v" release;
in
  stdenv.mkDerivation {
    pname = "soloist";
    inherit version;

    # The flake input is already the unpacked archive: soloist, the
    # changelog, and the license sit next to each other.
    dontUnpack = true;
    dontConfigure = true;
    dontBuild = true;
    dontStrip = true;

    nativeBuildInputs = [autoPatchelfHook makeWrapper];
    # libatomic, and on aarch64 libgcc_s, come from this output.
    # libm, libpthread, libdl, librt, and libc come with the dynamic linker.
    # pipewire and libpulseaudio are runtime loads, not NEEDED entries.
    buildInputs = [stdenv.cc.cc.lib pipewire libpulseaudio];

    installPhase = ''
      runHook preInstall
      install -Dm755 ${src}/soloist "$out/bin/soloist"
      install -Dm644 ${src}/THIRD_PARTY_LICENSES.txt "$out/share/doc/soloist/THIRD_PARTY_LICENSES.txt"
      install -Dm644 ${src}/CHANGELOG.md "$out/share/doc/soloist/CHANGELOG.md"
      runHook postInstall
    '';

    # wrapProgram moves the ELF to .soloist-wrapped. autoPatchelf still
    # patches that file.
    postFixup = ''
      wrapProgram "$out/bin/soloist" \
        --prefix LD_LIBRARY_PATH : ${lib.makeLibraryPath [pipewire libpulseaudio]} \
        --set-default SPA_PLUGIN_DIR ${pipewire}/lib/spa-0.2 \
        --set-default PIPEWIRE_MODULE_DIR ${pipewire}/lib/pipewire-0.3 \
        --set-default PIPEWIRE_CONFIG_DIR ${pipewire}/share/pipewire
    '';

    passthru.system = stdenv.hostPlatform.system;

    meta = {
      description = "Spotify Soloist Connect playback program";
      homepage = "https://developer.spotify.com/documentation/soloist/reference/downloads-and-updates";
      license = lib.licenses.unfree;
      sourceProvenance = [lib.sourceTypes.binaryNativeCode];
      platforms = ["x86_64-linux" "aarch64-linux" "armv7l-linux"];
    };
  }
