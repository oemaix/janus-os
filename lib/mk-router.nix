# SPDX-License-Identifier: Apache-2.0
# docs/09-build-and-deployment.md §3. Reads janus.hardware.board from the
# modules, picks the system, and returns a NixOS configuration. The image
# is config.system.build.janusImage. An empty configuration is not returned.
{
  nixpkgs,
  janus,
  sops-nix,
}: {
  modules ? [],
  board ? null,
  source ? null,
  configRevision ? null,
  name ? null,
  # Where the image is built. Pure flake evaluation has no currentSystem,
  # so the default is the x86_64 build host in docs/09 §4. janus-build on
  # another machine evaluates impurely, which supplies currentSystem.
  buildSystem ? builtins.currentSystem or "x86_64-linux",
}: let
  lib = nixpkgs.lib;
  boards = import ./boards.nix;
  # docs/13. A name stays out of this list until its boot path exists.
  # The television boards install the p212 FIP (FR-STB-007, D-0088).
  # The Toybrick TB-RK3399ProD is the exception: the profile is accepted
  # and does not choose a bootloader or a device tree (FR-STB-008).
  # intel-nuc-d54250wyk installs Limine for legacy BIOS and UEFI
  # (FR-HW-013, D-0092). khadas-vim1 installs the khadas-vim FIP
  # (FR-HW-014, D-0091). rpi1 is the Raspberry Pi 1 Model B. Every
  # strategy uses the raspberryPi platform, armv6kz with VFPv2, not
  # armv7l (FR-HW-016, D-0095, T-0194).
  implemented = [
    "x86_64-test"
    "yanyu-stx-r19f"
    "intel-nuc-d54250wyk"
    "nanopi-r4s"
    "rockpi-4c"
    "le-potato"
    "bestv-r3300-l"
    "jiesai-s65"
    "toybrick-tb-rk3399prod"
    "khadas-vim1"
    "rpi-zero-2w"
    "rpi3"
    "rpi4"
    "rpi2"
    "rpi1"
    "visionfive2"
  ];

  peek = lib.evalModules {
    modules =
      [
        janus.nixosModules.janus
        janus.nixosModules.boards
        {
          _module.check = false;
          _module.args.pkgs = {};
        }
      ]
      ++ modules
      ++ lib.optional (board != null) {
        janus.hardware.board = board;
      };
  };

  boardName = peek.config.janus.hardware.board;
  system =
    boards.${boardName} or (throw "janus.hardware.board '${boardName}' is not a known board.");

  nixos = let
    # docs/09 §4. aarch64 and x86_64 stay on the target's own pkgs
    # (emulated or native). armv6l, armv7l, and riscv64 default to cross.
    # Every Pi 1 strategy sets hostPlatform to examples.raspberryPi
    # (armv6kz, VFPv2). A bare armv6l triple does not set that arch
    # (D-0095, T-0194). Passing that triple as `system` would replace it.
    strategy = peek.config.janus.build.strategy;
    cross = strategy == "cross" && buildSystem != system;
    pi1 = system == "armv6l-linux";
    # T-0197. libmad 0.16.5 fails configure on these two systems only.
    # aarch64, x86_64, and riscv64 are 64-bit and take the earlier branch.
    arm32 = system == "armv6l-linux" || system == "armv7l-linux";
    hostPlatform =
      if pi1
      then nixpkgs.lib.systems.examples.raspberryPi
      else system;
    # T-0204. nixpkgs writes the build PATH into every foo2zjs wrapper.
    # That keeps gcc in the system closure. The wrappers call gs, dc,
    # basename, cat, expr, sed, rm, head, and tr. Drop this overlay when
    # pkgs/by-name/fo/foo2zjs/package.nix no longer copies $PATH.
    # T-0208. nixpkgs buildGoModule copies GOOS and GOARCH from the host
    # platform and leaves GOARM unset. A cross build then keeps the build
    # compiler default, GOARM=7. The Pi 1 is ARM1176 and needs GOARM=6.
    # Packages name buildGoModule, buildGoLatestModule, or a versioned
    # builder, and the argument may be a function. Drop the overlay when
    # pkgs/build-support/go/module.nix inherits GOARM with GOOS and GOARCH.
    goarmOverlay = final: prev: let
      goarm = prev.stdenv.hostPlatform.go.GOARM or "";
      inject = attrs:
        attrs
        // {
          env =
            lib.optionalAttrs (goarm != "") {GOARM = goarm;}
            // (attrs.env or {});
        };
      apply = builder: args:
        if lib.isFunction args
        then builder (finalAttrs: inject (args finalAttrs))
        else builder (inject args);
      # nixpkgs exposes buildGoModule as a set with __functor and
      # override. Replacing that set with a plain function drops
      # override. Copying override from the original set keeps the
      # attribute, but override rebuilds from the original functor and
      # drops the GOARM injection. Re-wrap the builder that override
      # returns (T-0208).
      wrap = builder:
        if lib.isAttrs builder
        then
          builder
          // {__functor = _: apply builder;}
          // lib.optionalAttrs (builder ? override) {
            override = args: wrap (builder.override args);
          }
          // lib.optionalAttrs (builder ? overrideDerivation) {
            overrideDerivation = fdrv: wrap (builder.overrideDerivation fdrv);
          }
        else apply builder;
      names = [
        "buildGoModule"
        "buildGoLatestModule"
        "buildGo126Module"
        "buildGo127Module"
      ];
    in
      lib.genAttrs (lib.filter (name: prev ? ${name}) names) (name: wrap prev.${name});
    foo2zjsOverlay = final: prev: {
      foo2zjs = prev.foo2zjs.overrideAttrs (old: {
        postPatch = let
          # final, not prev: an overlay sees prev.coreutils and
          # prev.gnused rebuilt with the final stdenv. The system
          # packages are the bootstrap builds (T-0204).
          runtime = lib.makeBinPath [
            final.bc
            final.ghostscript
            final.coreutils
            final.gnused
          ];
        in
          lib.replaceStrings
          [''sed -e "/BASENAME=/iPATH=$out/bin:$PATH" -i *-wrapper *-wrapper.in'']
          [''sed -e "/BASENAME=/iPATH=$out/bin:${runtime}" -i *-wrapper *-wrapper.in'']
          old.postPatch;
      });
    };
  in
    nixpkgs.lib.nixosSystem (
      {
        specialArgs = {
          janusSource = source;
          janusConfigRevision = configRevision;
          janusRevision = janus.rev or "unknown";
          nixpkgsRevision = nixpkgs.rev or "unknown";
          # Copies and shell scripts that only carry target paths. Their
          # builder is this machine, so an x86_64 host does not need qemu
          # to produce them for an aarch64 board.
          janusBuildPkgs = nixpkgs.legacyPackages.${buildSystem};
          # Locked rule-set trees. The rev is the pin; the narHash is in
          # flake.lock. docs/07 §8.
          janusGeodata = {
            geosite = janus.inputs.sing-geosite;
            geoip = janus.inputs.sing-geoip;
            iran = janus.inputs.iran-sing-box-rules;
          };
          # Locked Soloist archives. The narHash is in flake.lock. T-0010.
          janusSoloist = {
            "x86_64-linux" = janus.inputs.soloist-x86_64;
            "aarch64-linux" = janus.inputs.soloist-aarch64;
            "armv7l-linux" = janus.inputs.soloist-armv7l;
          };
          # Locked speech sources. The narHash is in flake.lock. D-0062.
          # Kodi 22 GBM players. The URL names branch main. flake.lock
          # records the commit and the narHash. This tree does not carry
          # the FFmpeg patches. D-0082, T-0136.
          janusKodiChannel = janus.inputs.oh-my-nix-channel;
          janusSpeech = {
            whisperSrc = janus.inputs.whisper-cpp;
            whisperModel = janus.inputs.whisper-base;
            piperSrc = janus.inputs.piper;
            voices = {
              "en_US-lessac-medium" = {
                model = janus.inputs.piper-en-us-lessac-medium;
                config = janus.inputs.piper-en-us-lessac-medium-json;
              };
              "ru_RU-irina-medium" = {
                model = janus.inputs.piper-ru-ru-irina-medium;
                config = janus.inputs.piper-ru-ru-irina-medium-json;
              };
              "fa_IR-amir-medium" = {
                model = janus.inputs.piper-fa-ir-amir-medium;
                config = janus.inputs.piper-fa-ir-amir-medium-json;
              };
              "zh_CN-huayan-medium" = {
                model = janus.inputs.piper-zh-cn-huayan-medium;
                config = janus.inputs.piper-zh-cn-huayan-medium-json;
              };
            };
          };
        };
        modules =
          [
            janus.nixosModules.janus
            janus.nixosModules.boards
            sops-nix.nixosModules.sops
          ]
          ++ modules
          ++ lib.optional (board != null) {
            janus.hardware.board = lib.mkForce board;
          }
          ++ lib.optional (name != null) {
            janus.system.hostName = lib.mkDefault name;
            janus.access.deploy.address = lib.mkDefault name;
          }
          ++ lib.optional (pi1 || cross) {
            nixpkgs.hostPlatform = hostPlatform;
          }
          ++ lib.optional cross {
            nixpkgs.buildPlatform = buildSystem;
          }
          ++ [
            {
              # T-0131. nixpkgs builds cronet-go with the build platform's
              # wrapped clang and the host triple. Drop that overlay when
              # https://github.com/NixOS/nixpkgs/issues/599930 is fixed.
              # T-0197. Drop the libmad patch when the pin fetches 9dd96b40.
              # T-0204. foo2zjs is every board. The other two stay conditional.
              # T-0208. GOARM follows the host platform on every board.
              nixpkgs.overlays =
                [foo2zjsOverlay goarmOverlay]
                ++ lib.optional cross (_final: prev: {
                  sing-box = prev.sing-box.override {
                    withNaiveOutbound = false;
                    withStaticCronet = false;
                  };
                })
                ++ lib.optional arm32 (_final: prev: {
                  libmad = prev.libmad.overrideAttrs (old: {
                    patches = (old.patches or []) ++ [../pkgs/libmad-cmake-and.patch];
                  });
                });
            }
          ];
      }
      // lib.optionalAttrs (!cross && !pi1) {inherit system;}
    );
in
  if !lib.elem boardName implemented
  then
    throw ''
      The board profile '${boardName}' is not implemented.
      Implemented boards are x86_64-test, yanyu-stx-r19f, intel-nuc-d54250wyk, nanopi-r4s, rockpi-4c, le-potato, bestv-r3300-l, jiesai-s65, toybrick-tb-rk3399prod, khadas-vim1, rpi-zero-2w, rpi3, rpi4, rpi2, rpi1, and visionfive2
      (docs/13-roadmap.md, docs/10-hardware-support.md).
    ''
  else nixos
