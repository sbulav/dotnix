# Serving NixOS updates from beez

2026-12-23 · dotnix `8c73bc2` · Nix 2.36.0 on `mz`

Keep `nix-serve-ng`. Have `beez` build the committed `main` lock first and
retain what each host actually runs. Keep the nightly input update as a
separate preview. This covers both the next deployment and machines that
skip several updates.

## What the hosts can use today

The [last successful run](http://beez.sbulav.ru:5001/20261222T230145Z-51b59aabdddb/status.json)
built and signed all three hosts from `238e453b` in 121 seconds. Six of the
ten retained runs succeeded for all hosts; the preceding four failed on
`zanoza` (`ssh beez 'cat /var/lib/nix-cache-builder/candidates/2*/status.json'`).
All three hosts list `beez` in `nix config show substituters` and require
signatures. Each candidate toplevel passed `nix store verify --no-contents
--sigs-needed 1 --store http://beez.sbulav.ru:5000` from `mz`. Full verification
of the individual `mz` and `zanoza` toplevels also passed on their respective
hosts.

| Host | Running system already present on beez, by NAR bytes | Latest candidate missing from the host's own store |
| --- | ---: | ---: |
| `mz` | 99.03% | 3 paths, 333,240 bytes |
| `zanoza` | 59.26% | 2,262 paths, 11.51 GiB |
| `beez` | 100% | None; the builder uses its own store |

For the middle column, compare each host's `nix path-info -r --json
--json-format 1 /run/current-system` with `nix path-info --all` on `beez`,
summing `narSize` by matching store path. For the last column, compare
`/var/cache/nix-builds/<host>-result` on `beez` with `nix path-info --all`
on the target. All 2,262 paths missing on `zanoza` and all three missing on
`mz` carried the `beez` signature. These are potential transfers, not observed
downloads. The running `zanoza` uses `dd3cfca`; the candidate uses `1fbe61b`
(`readlink -f /run/current-system` and the run's `status.json`).

## Where downloads failed

From December 22 at 09:53 through December 23 at 16:45 MSK, `mz` made 716
successful archive requests and received 215 archive HTTP 404s. There were
no archive requests from `zanoza` in the available window. The earlier
history was unavailable. To count archive requests separately from ordinary
`.narinfo` misses on `beez`:

```sh
journalctl -u nix-serve.service --since '2026-12-22' --until '2026-12-23 16:45:33' -o cat |
  awk '$6 == "\"GET" && $7 ~ /^\/nar\// {print $1, $9}' | sort | uniq -c
```

Of 212 distinct failed archive hashes, 208 matched `nix-store -qR
/run/current-system` on `zanoza`. None remained in `nix path-info --all` on
`beez`; all were present on `mz` by inspection time. The journal cannot show
which source ultimately supplied them. Stale metadata is plausible: `mz`
caches positive lookups for 30 days (`nix config show narinfo-cache-positive-ttl`),
but [cleanup](../modules/nixos/services/nix-cache-builder/default.nix#L729)
normally keeps only three nightly results per host. The [weekly GC](../modules/nixos/system/nix/default.nix#L94)
last ran December 21 (`systemctl list-timers nix-gc.timer` on `beez`).

## Changes in priority order

1. **Retain the deployed systems.** After a successful deployment, copy any
   missing paths from the trusted build machine into `beez` and root the
   exact deployed toplevel there. Replace that host's root only after the
   next successful deployment. Keep the committed `main` build rooted
   separately from the [nightly preview](../modules/nixos/services/nix-cache-builder/default.nix#L245).
   As an interim measure, raise `keepGenerations` from 3 to 10 to match
   `keepCandidates` (`df -h /nix/store` showed 326 GiB available on `beez`).
   Ten nights still would not cover an older deployment indefinitely.
2. **Give the LAN a clear priority.** Set `beez` to priority 5 for `mz` and
   `zanoza`; today it ties dotnix Cachix at 10. Keep public fallback and
   signature checks. Remove `beez`'s own HTTP URL from its client settings:
   the server exposes the same store. Try a one-day positive lookup TTL
   on clients if archive 404s persist; this also increases metadata queries
   to public caches. See [shared settings](../modules/nixos/system/nix/default.nix#L52)
   and `nix config show --json` for priority and TTL semantics.
3. **Let the builder fetch Noctalia.** Add the [Noctalia public key and URL](../systems/x86_64-linux/mz/default.nix#L74)
   to `beez`'s trusted keys and the builder's [explicit upstream list](../modules/nixos/services/nix-cache-builder/default.nix#L30),
   respectively. The build command replaces the system list. On December 22
   the single build slot started Noctalia at 02:07:53 and the next derivation
   at 02:43:50 MSK (`journalctl -u nix-cache-builder.service` on `beez`).
   The [exact output](https://noctalia.cachix.org/0liyc0h1v9k5863dcvpwqfs82lkg6irv.narinfo)
   was reachable from `beez` on December 23. Its availability at build time
   is unknown.

## Check the next update

Preview with `sys adopt .` before replacing the lock. On December 23 the
preview removed `superwhisper`, added after the nightly source revision.
Keep the committed lock in that case. [Adoption](../packages/sys/default.nix#L125)
checks only the local host; check all three states in `status.json` before
using a candidate for the fleet.

From the checkout on `mz`, check what still needs building with only the
LAN cache enabled:

```sh
nix build --dry-run --no-link --no-write-lock-file \
  --substituters http://beez.sbulav.ru:5000 \
  .#nixosConfigurations.zanoza.config.system.build.toplevel \
  .#nixosConfigurations.beez.config.system.build.toplevel \
  .#nixosConfigurations.mz.config.system.build.toplevel
```

This reported 22 derivations on the already populated `mz` store. Some
[system assembly work](../modules/nixos/services/nix-cache-builder/README.md#L260)
is expected because the nightly build uses a frozen `path:` tree. During
the next deployment, check the archive log for the target IP as well as
`mz`. The [deployment definitions](../lib/deploy/default.nix#L31) leave
[`fastConnection` at its default of false](https://github.com/serokell/deploy-rs/blob/0dda8bf218e333833cb7490fab343f86c5e26237/README.md),
so the destination can use its own substituters. A successful dry run
alone cannot confirm which server transferred the bytes.
