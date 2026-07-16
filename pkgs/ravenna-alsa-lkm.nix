# The MergingRavennaALSA kernel module, built against the kernelPackages set
# this derivation is called from (the flake overlay extends packagesFor, so a
# host always gets a module matching its running kernel).
{ lib, stdenv, kernel, src, version }:

stdenv.mkDerivation {
  pname = "ravenna-alsa-lkm-${kernel.version}";
  inherit src version;

  hardeningDisable = [ "pic" ];
  nativeBuildInputs = kernel.moduleBuildDependencies;
  enableParallelBuilding = true;

  # The module sources live under driver/. Glob rather than hardcoding the
  # unpack name so both github inputs ("source") and local `path:` overrides
  # (named after the directory) work.
  setSourceRoot = "sourceRoot=$(echo */driver)";

  makeFlags = [
    "KSRC=${kernel.dev}/lib/modules/${kernel.modDirVersion}/build"
  ];

  installPhase = ''
    make $makeFlags INSTALL_MOD_PATH="$out" modules_install
  '';

  meta = {
    description = "Merging Technologies' ALSA driver implementation of RAVENNA/AES67 (bondagit fork + multi-PCM work)";
    homepage = "https://github.com/mrobbetts/ravenna-alsa-lkm";
    license = lib.licenses.gpl3;
    platforms = lib.platforms.linux;
  };
}
