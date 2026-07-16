# aes67-linux-daemon-flake

A self-contained NixOS deployment for an AES67/RAVENNA audio endpoint:

- **`aes67-daemon`** — the daemon ([mrobbetts/aes67-linux-daemon](https://github.com/mrobbetts/aes67-linux-daemon), multi-PCM fork of bondagit's), with the React WebUI composed into the package (`$out/share/aes67-daemon/webui`).
- **`ravenna-alsa-lkm`** — the MergingRavennaALSA kernel module ([mrobbetts/ravenna-alsa-lkm](https://github.com/mrobbetts/ravenna-alsa-lkm)), built against the **host** kernel via a `kernelPackages` overlay extension.
- **`services.aes67-daemon`** — the single NixOS module wiring both up.

Both source repos are **non-flake inputs**: they stay clean for upstreaming, and
`flake.lock` is the *one* place their revisions live. The daemon's netlink ABI
headers and the kernel-module build share the same input, so they can never be
pinned apart.

## Usage

```nix
{
  inputs.aes67 = {
    url = "github:mrobbetts/aes67-linux-daemon-flake";
    inputs.nixpkgs.follows = "nixpkgs";
  };

  # in a host's modules:
  imports = [ inputs.aes67.nixosModules.default ];

  services.aes67-daemon = {
    enable = true;
    interface = "vl_audio";
    settings = {
      custom_node_id = "My AES67 Endpoint";
      # ...any daemon.conf key (freeform, merged over the package template)
    };
  };
}
```

Options match the daemon's `daemon.conf` (freeform `settings`) plus:
`interface`, `multicastBaseAddress`, `user`/`group`, `package`, and
`moduleVersionCheck` (see below).

## The module-version guard

`nixos-rebuild switch` does **not** reload an already-loaded kernel module.
A new daemon speaking netlink to a stale module is an ABI mismatch that has
previously hard-hung a machine. The module therefore refuses to start the
daemon (clean failure + instructions) when the loaded `MergingRavennaALSA`
srcversion differs from the packaged one. Disable with
`services.aes67-daemon.moduleVersionCheck = false` if you must.

After a deploy that changes the kernel module:
`sudo rmmod MergingRavennaALSA && sudo modprobe MergingRavennaALSA`
(with the daemon stopped), or reboot.

## Development workflows

### Landing a change (normal deploys)

```sh
# in the source repo: commit + push as usual, then in the consuming config:
nix flake update aes67-daemon-src        # and/or ravenna-alsa-lkm-src
nixos-rebuild switch ...
```

No hashes to compute, no rev strings to edit. `git log flake.lock` is the
deploy history.

### Benching uncommitted work (local checkout override)

Point an input at a working tree — dirty state included, no commit needed:

```sh
nixos-rebuild switch --override-input ravenna-alsa-lkm-src path:$HOME/git/ravenna-alsa-lkm \
                     --override-input aes67-daemon-src     path:$HOME/git/aes67-linux-daemon
```

The override is ephemeral (that one build). To make it sticky while iterating:
`nix flake lock --override-input <name> path:...`; drop it again with
`nix flake update <name>`.

Note a `path:` deploy has no provenance rev — land slices with a proper lock
bump. The module-version guard keeps the kernel side honest regardless.

### npmDepsHash

The WebUI's npm dependency closure is pinned by `npmDepsHash` in
`pkgs/aes67-daemon-webui.nix`. It only changes when `webui/package-lock.json`
changes; when it does, set it to `lib.fakeHash`, build, and copy in the
reported hash.

## Migrating from the overlay-based config

Replaces, in the consuming nixos config:
- `overlays/ravenna_alsa_lkm.nix` (and the `linuxKernel.packagesFor` stanza in `overlays/default.nix`)
- `overlays/pkgs/aes67-linux-daemon/`
- `overlays/pkgs/aes67-linux-daemon-webui/` (now internal to the daemon package)
- `modules/aes67-daemon.nix`

Renames: package `aes67-linux-daemon` → `aes67-daemon`; kernel module attr
`ravenna-alsa-lkm-bondagit` → `ravenna-alsa-lkm`. The `services.aes67-daemon`
option surface is unchanged, plus the new `moduleVersionCheck`.
