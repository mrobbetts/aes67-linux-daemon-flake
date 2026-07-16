# INTERNAL derivation: the React/vite WebUI. Not exposed as a package — the
# daemon derivation composes its dist/ into $out/share/aes67-daemon/webui.
# It exists as a separate derivation only because npm needs its own fetcher
# (npmDepsHash changes only when webui/package-lock.json changes).
{ lib, buildNpmPackage, src, version }:

buildNpmPackage {
  pname = "aes67-daemon-webui";
  inherit src version;

  # The webui subfolder is the whole project here; hoist it to the root so
  # buildNpmPackage (and its dependency prefetcher) see a plain npm package.
  postPatch = ''
    rm -r `ls | grep -v "webui"`
    mv webui/* ./
  '';

  # Hash of the npm dependency closure (from webui/package-lock.json).
  # Update with `lib.fakeHash` + the reported hash when the lockfile changes.
  npmDepsHash = "sha256-sj+E3fuVCnD/5Yy4yfg341bLGr7KL0xi29splNgf6uo=";
}
