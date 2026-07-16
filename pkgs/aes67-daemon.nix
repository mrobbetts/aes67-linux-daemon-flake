# The AES67 daemon, with the WebUI composed in ($out/share/aes67-daemon/webui).
#
# ravennaLkmSrc provides the kernel module's headers (common/ + driver/) that
# define the daemon<->kernel netlink ABI. The flake passes the SAME input here
# and to the kernel-module build, so the two can never be pinned apart.
{ lib
, stdenv
, cmake
, boost
, alsa-lib
, faac
, avahi
, systemd
, src
, ravennaLkmSrc
, cppHttplibSrc
, webui
, version
, useAvahi ? true
, useSystemd ? true
}:

stdenv.mkDerivation {
  pname = "aes67-daemon";
  inherit src version;

  nativeBuildInputs = [ cmake ];

  buildInputs = [ boost alsa-lib faac ]
    ++ lib.optional useAvahi avahi
    ++ lib.optional useSystemd systemd;

  # Upstream's build is an in-tree cmake configure from daemon/.
  configurePhase =
    let
      onOff = b: if b then "YES" else "NO";
    in ''
      cd daemon
      cmake \
        -DCPP_HTTPLIB_DIR=${cppHttplibSrc}/ \
        -DRAVENNA_ALSA_LKM_DIR=${ravennaLkmSrc} \
        -DENABLE_TESTS=ON \
        -DWITH_AVAHI=${onOff useAvahi} \
        -DFAKE_DRIVER=OFF \
        -DWITH_SYSTEMD=${onOff useSystemd} \
        .
    '';

  enableParallelBuilding = true;

  installPhase = ''
    mkdir -p $out/bin $out/scripts $out/etc $out/share/aes67-daemon

    cp aes67-daemon $out/bin/
    cp scripts/ptp_status.sh $out/scripts/

    # The upstream config template, for the NixOS module to merge settings over.
    cp daemon.conf $out/etc/daemon.conf

    # Compose the WebUI: one package, one http_base_dir.
    cp -r ${webui}/lib/node_modules/*/dist $out/share/aes67-daemon/webui
  '';

  passthru = { inherit webui; };

  meta = {
    description = "A Linux implementation of the AES67 interoperability standard (bondagit fork + multi-PCM work), WebUI included";
    homepage = "https://github.com/mrobbetts/aes67-linux-daemon";
    license = lib.licenses.gpl3;
    platforms = lib.platforms.linux;
  };
}
