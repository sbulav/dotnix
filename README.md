# My configuration files managed with NixOS flake

[![Nix](https://img.shields.io/badge/NIX-5277C3.svg?style=for-the-badge&logo=NixOS&logoColor=white)](https://builtwithnix.org/)
[![NixOS](https://img.shields.io/badge/NIXOS-5277C3.svg?style=for-the-badge&logo=NixOS&logoColor=white)](https://nixos.org/)
[![Check flake inputs](https://github.com/sbulav/dotnix/actions/workflows/cachix.yaml/badge.svg)](https://github.com/sbulav/dotnix/actions/workflows/cachix.yaml)

## Configuration

This flake manages the NixOS hosts `mz`, `zanoza`, and `beez`, plus the Apple
Silicon Mac `mba13`. NixOS desktops use Hyprland with Noctalia. Home Manager
provides user configuration on both platforms.

Edit `hosts/<host>/system.nix` for system settings and `hosts/<host>/home.nix`
for user settings. [The host inventory](hosts/default.nix) sets each machine's
platform and primary user for both the system and Home Manager.
The loader in `flake/` discovers reusable
modules in `modules/`, local packages in `packages/`, and checks in `checks/`. See
[AGENTS.md](AGENTS.md) for how to trace a setting and validate a change.

[CI](.github/workflows/cachix.yaml) checks formatting, runs `statix` and
`deadnix`, builds the flake checks, evaluates every system and home profile,
and builds the three NixOS systems from the committed lock file.
Pull requests also get a [parity report](scripts/parity/parity.py) of what they
change in every host, home, and output.
[A nightly workflow](.github/workflows/darwin.yaml) builds the Darwin system.

## Daily use

The [`sys` wrapper](packages/sys/default.nix) uses `SYS_FLAKE` or the nearest
enclosing `flake.nix`. `sys rebuild [flake]` switches the system.
On NixOS, `sys test [flake]` activates a configuration for the current boot.
Use `sys update nixpkgs` to update just the `nixpkgs` input.

### Server checks from a workstation

The workstation `sys` package uses your usual SSH access to `zanoza` and
`beez`. Try it from the checkout with `nix run .#sys -- status` before
rebuilding the workstation. These commands leave both running systems alone.

| Command | What it shows |
| --- | --- |
| `sys status` | Both hosts, failed units, free space, DNS, tank health and backup status. Append a host for one server. |
| `sys doctor zanoza` | Detailed storage, containers, Immich and Jellyfin health, and this boot's recent errors. Use `beez` for Grafana and backup details. |
| `sys backups` | Snapshot ages, sample restores and the last Immich database rehearsal from beez's published metrics. |
| `sys logs -f jellyfin` | Follow the running container's journal on zanoza. Omit `-f` for the latest 80 lines. Use `sys logs prometheus beez` for a host unit. |
| `sys diff beez` | Build the candidate locally and compare closure names and versions with the running server. Changes affecting only store hashes are omitted. |

Journal reads use `sudo -n` on the server. Status and diagnostics return a
nonzero exit code for failed checks or missing or stale backup reports.
New database metrics remain unknown until their respective timers run on beez.

## Runbooks

- [Verify YubiKey GPG signing and fallback](docs/yubikey-gpg-setup.md)
- [Manage SOPS secrets](modules/shared/security/sops/README.md)
- [Replace a Zanoza disk](docs/zanoza-disk-replacement.md)
- [Operate monitoring on Beez](docs/monitoring-migration.md)
- [Interpret the backup checks](modules/nixos/services/zanoza-external-monitoring/README.md)
- [Recover Immich, photos and OpenCloud](modules/nixos/services/restic/README.md)

## Credits

Kudos for config inspiration to:

- [Introduction to Nix & NixOS](https://nixos-and-flakes.thiscute.world/introduction/)
- [Nix for MacOS by dustinlyons](https://github.com/dustinlyons/nixos-config)
- [Nix starter configs by Misterio77](https://github.com/Misterio76/nix-starter-configs)
- [Nix configs with snowlake by Jake Hamilton](https://github.com/jakehamilton/config)

You might also want to check out my blog with [#Nix category](https://sbulav.github.io/categories/#nix)
