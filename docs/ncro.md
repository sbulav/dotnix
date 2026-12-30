# Should dotnix use ncro?

Defer ncro. Keep `beez` first because it [retains our deployments][retention]
on the LAN. All tests kept that policy. On `mz`, moving `cache.nixos.org`
to second place performed similarly to racing the public caches through
ncro for one package. The [shared NixOS settings][mz] now prefer the
official cache over dotnix and Noctalia.

## Measurements on mz, 2026-12-30

Medians of five runs per configuration, in milliseconds of wall time.
These measure metadata lookups, not downloads or rebuild time.

| `nix path-info` for 100 paths on `beez` | Direct | Local ncro |
| --- | ---: | ---: |
| Empty path metadata caches | 186 | 358 |
| Repeat with Nix's own cache warm | 17 | 17 |
| Fresh Nix client, proxy already warm | 186 | 25 |

This tests one store directly, not Nix's choice between substituters.
The last row reuses the cold direct baseline. A new client benefits only
if the proxy already knows those paths ([default route lifetime: one hour][ttl-proxy]).
On one machine, [Nix already caches hits and misses per substituter][ttl].
`nix config show` on `mz` reported 24 hours for hits and one hour for misses.

| `nix-store --realise --dry-run` for `hello` and four dependencies | Empty path metadata caches |
| --- | ---: |
| Original `mz`: `beez` → dotnix → Noctalia → `cache.nixos.org` | 586 |
| ncro with those same priorities (5, 10, 12, 20) | 490 |
| Native Nix: `beez` → `cache.nixos.org` → dotnix → Noctalia | 248 |
| ncro: `beez` first, all three public caches at priority 10 | 217 |

The native reorder (229–267 ms) and public race (212–263 ms) overlap.
The proxy [starts probes before listening][probes] and [shares its HTTP
client][client] with the router, so some connection setup may fall outside
the timer. The native baseline also included an extra unprioritized
`https://cache.nixos.org/` entry (`nix config show substituters`).

### Isolating the native priority change

A second series used the same four explicit URLs in both orders. Only
the priority of `cache.nixos.org` changed. All 20 dry runs planned the
same five paths. Compare within each row, not across series.

| Native Nix, no cached path metadata | Priority 20 (last) | Priority 6 (second) |
| --- | ---: | ---: |
| Empty cache | 779 | 378 |
| Server info cached for all four URLs | 871 | 180 |

`--debug` showed Nix checking all four caches for `hello` and finding
all four dependencies on `beez`. The reorder won every pair here, but
could delay a dotnix-only or Noctalia-only hit.

### Full mz candidate

For [candidate `20261229T230256Z-20bc32a76cab`][candidate], both orders
found all 3,216 paths on `beez`. The same dry run with cached server info
took 1.50 and 0.54 seconds at priority 20, and 0.69 and 0.82 seconds at
priority 6. The `NARs` table contained only `beez` entries in all four runs.
This confirms LAN preference but tells us nothing about public fallback speed.

## What ncro would change

- [Nix 2.36.0 orders caches by priority][priority] and [checks them in
  sequence for each path][lookup]. Different paths can overlap.
  Despite the [10% tie-breaker described in ncro's docs][config], the
  [v2.5.0 router][race] tries priority groups in order and races `HEAD`
  requests **within** a group. It then [fetches and stores the winning
  metadata][winner]. Keeping four distinct priorities leaves no peers
  to race and adds a request on a cold LAN hit.
- [ncro streams NARs without storing them][ncro]. The [builder on beez][beez]
  still builds and retains closures, publishes candidates and serves signed
  binaries. Its [explicit `--substituters`][builder] bypasses system defaults.
  Client routing cannot fix missing builds or retention gaps.
- The [Mac][mac] gives `beez` and dotnix equal priority and now uses the
  same five-second connection timeout as NixOS. That [native setting][timeout]
  affects all caches per connection attempt. Consider ncro's
  [per-cache timeouts and `on_unavailable = "skip"`][unavailable] if only
  `beez` needs a short timeout. Off-LAN behavior remains untested. With [ncro as the sole
  substituter][module], a proxy outage cuts off access to all upstreams.

## Measurement details

Tested dotnix `e077a8b`, `nix --version` 2.36.0 and the [v2.5.0 Linux
amd64 release][release] on loopback, with the [configured signing keys][mz].
Each trial used a fresh temporary Nix cache (`XDG_CACHE_HOME` and
`NIX_CACHE_HOME`) and a fresh ncro SQLite database. Proxy startup was
outside the timer. The order of configurations varied between trials.

- LAN: sort `nix-store -qR /nix/var/nix/profiles/system` lexically and
  take every 28th path starting with the first (100 of 2,800, profile
  `adp10aqbvqzdln0vsymr02fm9c6r4shv`). Run `nix path-info --store URL`
  with all 100 paths in one command, using `http://beez.sbulav.ru:5000`
  or a proxy with only that upstream. Both returned all 100 paths.
  The deployed profile is [deliberately retained on beez][retention];
  this sample doesn't estimate the hit rate for a new revision.
- Mixed: use `nix-store --store "$emptyRoot" -r --dry-run` with
  `/nix/store/s8pga4pj15p7yhx2ksgcy12rif9xqbrc-hello-2.12.3` and a new
  local store per trial. Use system defaults for the baseline and
  `--substituters` for each alternative (priority 6 for the official
  cache in the native variant). The first series checked the path count.
- Native follow-up: alternate the two `--substituters` orders. For the
  cached server info case, run `nix store info --store URL` for each
  upstream before timing. Verify four `BinaryCaches` rows and zero `NARs`
  rows in the temporary Nix cache, then compare the actual path sets.
  Like [upstream's benchmark][bench], these tests exclude NAR throughput.

[candidate]: http://beez.sbulav.ru:5001/20261229T230256Z-20bc32a76cab/status.json
[probes]: https://github.com/manic-systems/ncro/blob/v2.5.0/ncro/src/cli.rs#L387-L395
[client]: https://github.com/manic-systems/ncro/blob/v2.5.0/crates/upstream/src/lib.rs#L169-L175
[ttl-proxy]: https://github.com/manic-systems/ncro/blob/v2.5.0/docs/configuration.md#L232
[timeout]: https://github.com/NixOS/nix/blob/2.36.0/src/libstore/include/nix/store/filetransfer.hh#L71-L79
[ttl]: https://github.com/NixOS/nix/blob/2.36.0/src/libstore/nar-info-disk-cache.cc#L258-L279
[priority]: https://github.com/NixOS/nix/blob/2.36.0/src/libstore/store-registration.cc#L116-L159
[lookup]: https://github.com/NixOS/nix/blob/2.36.0/src/libstore/misc.cc#L91-L152
[config]: https://github.com/manic-systems/ncro/blob/v2.5.0/docs/configuration.md#L77-L78
[race]: https://github.com/manic-systems/ncro/blob/v2.5.0/crates/router/src/lib.rs#L791-L934
[winner]: https://github.com/manic-systems/ncro/blob/v2.5.0/crates/router/src/lib.rs#L1092-L1171
[ncro]: https://github.com/manic-systems/ncro/tree/v2.5.0#synopsis
[beez]: ../hosts/beez/system.nix#L368-L387
[builder]: ../modules/nixos/services/nix-cache-builder/default.nix#L31-L37
[unavailable]: https://github.com/manic-systems/ncro/blob/v2.5.0/docs/configuration.md#unreachable-upstreams
[mac]: ../modules/darwin/system/nix/default.nix#L17-L31
[module]: https://github.com/manic-systems/ncro/blob/v2.5.0/README.md#L477-L486
[release]: https://github.com/manic-systems/ncro/releases/tag/v2.5.0
[mz]: ../modules/nixos/system/nix/default.nix#L118-L159
[retention]: ../modules/nixos/services/nix-cache-builder/README.md#L496-L519
[bench]: https://github.com/manic-systems/ncro/blob/v2.5.0/docs/benchmarks.md
