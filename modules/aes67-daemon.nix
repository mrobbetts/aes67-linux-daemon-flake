# services.aes67-daemon — the single deployment surface for the AES67 endpoint:
# the daemon (+ its WebUI, composed into the package) and the MergingRavennaALSA
# kernel module (host-kernel-keyed via the flake overlay).
{ config, lib, pkgs, ... }:

with lib;

let

  cfg = config.services.aes67-daemon;
  settingsFormat = pkgs.formats.json { };
  kmodPackage = config.boot.kernelPackages.ravenna-alsa-lkm;

  # The canonical device unit for a network interface (works for physical and
  # virtual/vlan interfaces alike).
  deviceUnit = "sys-subsystem-net-devices-${cfg.interface}.device";

in

{

  ###### interface

  options.services.aes67-daemon = {

    enable = mkEnableOption "the AES67 daemon";

    package = mkOption {
      type = types.package;
      default = pkgs.aes67-daemon;
      defaultText = literalExpression "pkgs.aes67-daemon";
      description = "Which aes67-daemon package to use (WebUI is composed inside).";
    };

    user = mkOption {
      type = types.str;
      default = "aes67-daemon";
      description = "User as whom to run the aes67-daemon.";
    };

    group = mkOption {
      type = types.str;
      default = "aes67-daemon";
      description = "Group under which to run the aes67-daemon.";
    };

    interface = mkOption {
      type = types.str;
      default = "lo";
      description = "Network interface the daemon binds to (RTP/SAP/PTP + WebUI).";
    };

    multicastBaseAddress = mkOption {
      type = types.int;
      default = 1;
      description = ''
        The base multicast address component to use for RTP streams. For a
        given value x, a base multicast address of 239.x.0.1 will be used.
      '';
    };

    moduleVersionCheck = mkOption {
      type = types.bool;
      default = true;
      description = ''
        Refuse to start the daemon when the loaded MergingRavennaALSA module's
        srcversion differs from the packaged one. `nixos-rebuild switch` does
        NOT reload an already-loaded kernel module, and a new daemon speaking
        netlink to a stale module is an ABI mismatch that has previously
        hard-hung the machine — this converts that hazard into a clean service
        failure telling you to reload the module (rmmod/insmod) or reboot.
      '';
    };

    # Freeform options merged over the daemon.conf provided by the package.
    settings = mkOption {
      description = "Freeform daemon.conf settings, merged over the package's template.";
      type = types.submodule {
        freeformType = settingsFormat.type;
        options = {
          status_file = mkOption {
            type = types.str;
            default = "/var/lib/aes67-daemon/status.json";
            description = "Path to the status.json file (persisted stream/card topology).";
          };
          http_port = mkOption {
            type = types.port;
            default = 8080;
            description = "The port at which the REST API + WebUI are hosted.";
          };
        };
      };
      default = { };
      example = {
        custom_node_id = "My AES67 Endpoint";
      };
    };
  };


  ###### implementation

  config = mkIf cfg.enable {

    # The kernel module, built against the host kernel by the flake overlay.
    boot.extraModulePackages = [ kmodPackage ];
    boot.kernelModules = [ "MergingRavennaALSA" ];

    environment.systemPackages = [ cfg.package ];

    users.users = mkIf (cfg.user == "aes67-daemon") {
      aes67-daemon = {
        group = cfg.group;
        createHome = false;
        description = "aes67-daemon user";
        isSystemUser = true;
      };
    };

    users.groups = mkIf (cfg.group == "aes67-daemon") {
      aes67-daemon = { };
    };

    systemd.services.aes67-daemon = {

      wantedBy = [ "multi-user.target" ];

      # Bind the service to its audio interface: wait for the device at start,
      # stop if it disappears. ([Unit]-section keys — deliberately NOT in
      # serviceConfig, where systemd would ignore them.)
      after = [ deviceUnit ];
      wants = [ deviceUnit ];
      bindsTo = [ deviceUnit ];

      serviceConfig =
        let
          configJSONFile =
            let
              upstreamJSON = builtins.fromJSON (builtins.readFile "${cfg.package}/etc/daemon.conf");
              baseAddrToAddr = x: "239.${toString x}.0.1";
              # The package's daemon.conf template, merged (recursiveUpdate, so
              # nested values merge rather than clobber) with cfg.settings, then
              # the package-derived paths that can't be settings defaults
              # (defaults land in documentation and may not reference pkgs).
            in
            settingsFormat.generate "aes67-daemon.conf" (lib.recursiveUpdate upstreamJSON cfg.settings // {
              http_base_dir = "${cfg.package}/share/aes67-daemon/webui";
              rtp_mcast_base = baseAddrToAddr cfg.multicastBaseAddress;
              ptp_status_script = "${cfg.package}/scripts/ptp_status.sh";
              interface_name = cfg.interface;
            });

          moduleCheck = pkgs.writeShellScript "aes67-module-version-check" ''
            set -eu
            if ! loaded=$(cat /sys/module/MergingRavennaALSA/srcversion 2>/dev/null); then
              echo "MergingRavennaALSA is not loaded — modprobe it (or reboot) before starting the daemon." >&2
              exit 1
            fi
            # .ko, or .ko.xz/.ko.zst when the kernel compresses modules; never
            # the .ko.cer signing certificate that sits beside it.
            ko=$(find ${kmodPackage} -name 'MergingRavennaALSA.ko*' ! -name '*.cer' -print -quit)
            built=$(${pkgs.kmod}/bin/modinfo -F srcversion "$ko")
            if [ "$loaded" != "$built" ]; then
              echo "Loaded MergingRavennaALSA srcversion ($loaded) != packaged ($built)." >&2
              echo "A stale module survived nixos-rebuild switch. Reload it (rmmod MergingRavennaALSA && modprobe MergingRavennaALSA) or reboot." >&2
              exit 1
            fi
          '';
        in
        {
          Type = "notify";

          # Will be adjusted by the service during startup
          WatchdogSec = 10;

          ExecStartPre = mkIf cfg.moduleVersionCheck moduleCheck;
          ExecStart = "${cfg.package}/bin/aes67-daemon --config ${configJSONFile}";
          User = cfg.user;
          Group = cfg.group;
          RuntimeDirectory = "aes67-daemon";
          StateDirectory = "aes67-daemon";

          ### Customizations
          # --- Real-time scheduling ---
          CPUSchedulingPolicy = "fifo";
          CPUSchedulingPriority = 80;
          RestrictRealtime = "no";

          # --- Memory locking (prevent page faults during processing) ---
          LimitMEMLOCK = "infinity";
          LimitRTPRIO = 99;

          # --- Reduce timer wakeup granularity ---
          TimerSlackNSec = 1;

          # --- Optional: pin to specific CPU cores to avoid migration ---
          # CPUAffinity=2 3

          ###
          # Hardening, taken from upstream.
          CapabilityBoundingSet = "";
          DevicePolicy = "closed";
          LockPersonality = "yes";

          MemoryDenyWriteExecute = "yes";
          NoNewPrivileges = "yes";
          PrivateDevices = "yes";
          PrivateMounts = "yes";
          PrivateTmp = "yes";
          PrivateUsers = "yes";
          ProcSubset = "all";
          ProtectClock = "yes";
          ProtectControlGroups = "yes";
          ProtectHome = "yes";
          ProtectHostname = "yes";
          ProtectKernelLogs = "yes";
          ProtectKernelModules = "yes";
          ProtectKernelTunables = "yes";
          ProtectProc = "invisible";
          ProtectSystem = "strict";
          RemoveIPC = "yes";
          RestrictAddressFamilies = "AF_INET AF_NETLINK AF_UNIX";
          RestrictNamespaces = "yes";
          #RestrictRealtime = "yes";
          RestrictSUIDSGID = "yes";
          SystemCallArchitectures = "native";

          SystemCallFilter = [
            "~@clock"
            "~@cpu-emulation"
            "~@debug"
            "~@module"
            "~@mount"
            "~@obsolete"
            "~@privileged"
            "~@raw-io"
            "~@reboot"
            "~@resources"
            "~@swap"
          ];
          UMask = "077";

          # Paths matching daemon.conf. The status.json DIRECTORY is writable
          # (not just the file) so atomic tmp+rename persistence works.
          ReadOnlyPaths = configJSONFile;
          ReadWritePaths = builtins.dirOf cfg.settings.status_file;
        };
    };
  };
}
