# The MergingRavennaALSA kernel module, built against the kernelPackages set
# this derivation is called from (the flake overlay extends packagesFor, so a
# host always gets a module matching its running kernel).
{ lib, stdenv, kernel, kernelModuleMakeFlags, src, version }:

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

  # kernelModuleMakeFlags is what nixpkgs requires every out-of-tree module
  # build to hand to Kbuild: the toolchain and architecture settings, and the
  # module signing rule. With it, modules_install signs the module and writes
  # the MergingRavennaALSA.ko.cer certificate next to it, which the system's
  # module tree (aggregateModules) merges into modules.cer. Without that file
  # the system build fails with "cat: updates/MergingRavennaALSA.ko.cer: No
  # such file or directory".
  makeFlags = kernelModuleMakeFlags ++ [
    "KSRC=${kernel.dev}/lib/modules/${kernel.modDirVersion}/build"
    "INSTALL_MOD_PATH=${placeholder "out"}"
  ];

  # The stdenv install phase (rather than a hand-written one) so the flags are
  # passed as nixpkgs intends, whether or not structured attributes are on.
  installTargets = [ "modules_install" ];

  meta = {
    description = "Merging Technologies' ALSA driver implementation of RAVENNA/AES67 (bondagit fork + multi-PCM work)";
    homepage = "https://github.com/mrobbetts/ravenna-alsa-lkm";
    license = lib.licenses.gpl3;
    platforms = lib.platforms.linux;
  };
}
