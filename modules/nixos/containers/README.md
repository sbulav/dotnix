# Containers and host services

`custom.containers.<name>` is for applications that run in a NixOS container.
Services that run directly on the host live under `custom.services.<name>`.

## Shared plumbing

`shared/shared-container-plumbing.nix` sets up what the private-network
applications have in common: addresses, outbound NAT, the resolver inside the
container and read-only secret mounts. Import it from the application module:

```nix
imports = [
  (import ../shared/shared-container-plumbing.nix {
    name = "immich";
    localAddress = "172.16.64.109";
    secrets.immich_config = lib.custom.secrets.containers.appConfig "immich";
  })
];
```

The application module still declares its own route, data mounts, firewall ports,
secret consumers and `stateVersion`. A secret that only the host reads, or that
depends on an option, is also declared there.

Each host can override these options per application:

| Option | Default |
|---|---|
| `hostAddress` | `172.16.64.10` |
| `localAddress` | set by the application |
| `externalInterface` | `enp3s0`; absent when the application passes `nat = false` |
| `resolverSettings` | `lib.custom.dns.resolvedSettings`; a value replaces all of it |

A host has one NAT interface. If its containers name different ones, evaluation
fails with a conflict.

Two containers do not use the plumbing. AdGuard is the resolver, so it cannot
point at itself, and it also needs DNS port forwards. Traefik runs on the host
network.

## Renamed options

These services never ran in a container. Their options moved, and nothing else
about them changed: units, data paths, users and secrets are the same.

| Old name | New name |
|---|---|
| `custom.containers.restic` | `custom.services.restic` |
| `custom.containers.nfs` | `custom.services.nfs` |
| `custom.containers.ups` | `custom.services.ups` |
| `custom.containers.prometheus` | `custom.services.prometheus` |
| `custom.containers.loki` | `custom.services.loki` |
| `custom.containers.msmtp` | `custom.services.msmtp` |

The old names still work and print a warning that gives the new one. To migrate
a host, move the block from `custom.containers` to `custom.services` unchanged.
The aliases are the `mkRenamedFromContainers` list in each module; delete them once
no configuration uses the old names. An option added after the move needs no alias.

`herdr-remote`, `gymup-report` and `gstrummer` are still under
`custom.containers` although they do not run in one. They have not been moved yet.
