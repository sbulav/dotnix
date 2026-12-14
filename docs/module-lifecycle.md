# Retiring a module or host

Check active system and home profiles, including suite defaults. Keep modules
that are disabled by default if a profile still needs them.

When retiring a module or host, remove its profiles or definitions and any
dedicated integrations. Check CI, deployment targets, cache builders, routes,
identity clients, dashboards and access keys. Follow the
[SOPS guide](../modules/shared/security/sops/README.md) for recipient changes.

Leave datasets and state directories intact. Deleting host data requires a
separate decision.

To restore a retired configuration, retrieve it from Git history, remove
obsolete credentials and workarounds, update it for the pinned inputs, then
enable and build the intended profile.
