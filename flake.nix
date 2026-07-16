{
  description = "AES67/RAVENNA audio endpoint: aes67-daemon (+ WebUI) and the ravenna-alsa-lkm kernel module, as a self-contained flake";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

    # The two source repos are plain source inputs (not flakes): the repos stay
    # clean for upstreaming, and flake.lock is the ONE place their revisions are
    # pinned — `nix flake update <input>` replaces the old rev/hash editing.
    aes67-daemon-src = {
      url = "github:mrobbetts/aes67-linux-daemon/multi-pcm-stage1-personal-rebased";
      flake = false;
    };
    ravenna-alsa-lkm-src = {
      url = "github:mrobbetts/ravenna-alsa-lkm/multi-pcm-stage1-rebased";
      flake = false;
    };

    # Third-party header-only HTTP lib the daemon builds against, pinned to the
    # exact rev the daemon expects (bondagit's fork).
    cpp-httplib-src = {
      url = "github:bondagit/cpp-httplib/07c6e58951931f8c74de8291ff35a3298fe481c4";
      flake = false;
    };
  };

  outputs = { self, nixpkgs, aes67-daemon-src, ravenna-alsa-lkm-src, cpp-httplib-src }:
    let
      system = "x86_64-linux";

      # One version string for the composed daemon+webui build.
      version = "2.1.2-multipcm";

      overlay = final: prev: {
        # The daemon package COMPOSES the WebUI (an internal npm derivation)
        # into $out/share/aes67-daemon/webui — consumers see one package.
        aes67-daemon = final.callPackage ./pkgs/aes67-daemon.nix {
          inherit version;
          src = aes67-daemon-src;
          ravennaLkmSrc = ravenna-alsa-lkm-src;   # netlink ABI headers — SAME input as the module build, lockstep by construction
          cppHttplibSrc = cpp-httplib-src;
          webui = final.callPackage ./pkgs/aes67-daemon-webui.nix {
            inherit version;
            src = aes67-daemon-src;
          };
        };

        # Kernel-keyed: extend every kernelPackages set so the module always
        # builds against the HOST kernel (config.boot.kernelPackages.ravenna-alsa-lkm).
        linuxKernel = prev.linuxKernel // {
          packagesFor = kernel:
            (prev.linuxKernel.packagesFor kernel).extend (lpFinal: lpPrev: {
              ravenna-alsa-lkm = lpPrev.callPackage ./pkgs/ravenna-alsa-lkm.nix {
                inherit version;
                src = ravenna-alsa-lkm-src;
              };
            });
        };
      };

      # For the flake's own `packages` output only (the NixOS-module path uses
      # the host's nixpkgs + config): faac is unfree, permit exactly it.
      pkgs = import nixpkgs {
        inherit system;
        overlays = [ overlay ];
        config.allowUnfreePredicate = pkg:
          builtins.elem (nixpkgs.lib.getName pkg) [ "faac" ];
      };
    in
    {
      overlays.default = overlay;

      # The single deployment surface: services.aes67-daemon.*
      # Injects the overlay itself, so importing this module is all a host needs.
      nixosModules.default = { ... }: {
        imports = [ ./modules/aes67-daemon.nix ];
        nixpkgs.overlays = [ overlay ];
      };
      nixosModules.aes67-daemon = self.nixosModules.default;

      # Build/CI conveniences (`nix build .#aes67-daemon`). The kernel module
      # here is compiled against this flake's nixpkgs DEFAULT kernel purely as a
      # compile check — real deployments get it via the overlay, host-kernel-keyed.
      packages.${system} = {
        aes67-daemon = pkgs.aes67-daemon;
        ravenna-alsa-lkm = pkgs.linuxPackages.ravenna-alsa-lkm;
        default = pkgs.aes67-daemon;
      };
    };
}
