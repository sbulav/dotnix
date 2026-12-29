{
  lib,
  pkgs,
  runCommand,
  ...
}:
let
  # Real application modules, with the NixOS option groups they write to stubbed.
  evaluate = settings: evaluateAll [ settings ];
  evaluateAll =
    settings:
    (lib.evalModules {
      specialArgs = {
        inherit lib pkgs;
        namespace = "custom";
        inputs = { };
      };
      modules = [
        ../../modules/nixos/containers/flood
        ../../modules/nixos/containers/immich
        ../../modules/nixos/containers/authelia
        ../../modules/nixos/services/restic
        ../../modules/nixos/services/nfs
        ../../modules/nixos/services/ups
        ../../modules/nixos/services/prometheus
        ../../modules/nixos/services/loki
        ../../modules/nixos/services/msmtp
        {
          # Disabled modules still define option groups this check has no use for.
          config._module.check = false;
          options =
            lib.genAttrs [ "systemd" "containers" ] (
              _:
              lib.mkOption {
                type = lib.types.attrsOf lib.types.anything;
                default = { };
              }
            )
            // {
              warnings = lib.mkOption {
                type = lib.types.listOf lib.types.str;
                default = [ ];
              };
              sops.secrets = lib.mkOption { type = lib.types.attrs; };
              # Applications add to this list, which `anything` does not merge.
              networking = lib.mkOption {
                type = lib.types.submodule {
                  freeformType = lib.types.attrsOf lib.types.anything;
                  options.nat.internalInterfaces = lib.mkOption {
                    type = lib.types.listOf lib.types.str;
                    default = [ ];
                  };
                };
                default = { };
              };
              custom.containers.traefik.routes = lib.mkOption { type = lib.types.attrs; };
              custom.containers.adguard.enable = lib.mkOption { default = false; };
              custom.security.sops.secrets = lib.mkOption {
                type = lib.types.attrsOf lib.types.anything;
                default = { };
              };
            };
          # sops-nix derives the path from the name.
          config.sops.secrets = lib.genAttrs [ "immich_config" ] (name: {
            path = "/run/secrets/${name}";
          });
        }
      ]
      ++ map (custom: { config = { inherit custom; }; }) settings;
    }).config;

  resolve =
    container:
    let
      inside = container.config { };
    in
    assert inside.services.resolved.enable;
    assert !inside.networking.useHostResolvConf;
    inside.services.resolved.settings.Resolve;

  defaults = evaluate { containers.flood.enable = true; };
  moved = evaluate {
    containers.flood = {
      enable = true;
      hostAddress = "10.0.0.1";
      localAddress = "10.0.0.2";
      externalInterface = "eth9";
      resolverSettings.DNS = "10.0.0.53";
    };
  };
  withSecret = evaluate {
    containers.immich = {
      enable = true;
      secret_file = "secrets/beez/default.yaml";
    };
  };

  # The names these services had before they left `custom.containers`.
  relocated = [
    "restic"
    "nfs"
    "ups"
    "prometheus"
    "loki"
    "msmtp"
  ];
  together = evaluate {
    containers.flood.enable = true;
    containers.immich = {
      enable = true;
      resolverSettings.DNS = "10.0.0.53";
    };
  };

  # Priorities must survive the aliases, in either direction.
  priorities = evaluateAll [
    {
      containers.nfs.enable = lib.mkDefault true;
      containers.ups.enable = lib.mkForce false;
      services.ups.enable = true;
      containers.loki.enable = true;
      services.loki.enable = lib.mkForce false;
      containers.restic.telegram.enable = lib.mkDefault false;
    }
    {
      containers.nfs.filesystems = lib.mkForce [ ];
      containers.restic.telegram.enable = true;
    }
  ];
  viaOldNames = evaluate {
    containers = lib.genAttrs relocated (_: {
      enable = true;
    });
  };
in
# Defaults are the household resolver and the zanoza uplink.
assert defaults.containers.flood.privateNetwork;
assert defaults.networking.nat.externalInterface == "enp3s0";
assert defaults.networking.nat.internalInterfaces == [ "ve-flood" ];
assert resolve defaults.containers.flood == lib.custom.dns.resolvedSettings;

# A host changes all of it through options, and the route follows the address.
assert moved.containers.flood.hostAddress == "10.0.0.1";
assert moved.containers.flood.localAddress == "10.0.0.2";
assert moved.networking.nat.externalInterface == "eth9";
assert resolve moved.containers.flood == { DNS = "10.0.0.53"; };
assert lib.hasInfix "//10.0.0.2:" moved.custom.containers.traefik.routes.flood.url;

# Secrets come from the application's own file and are mounted read-only.
assert withSecret.containers.immich.bindMounts."/run/secrets/immich_config".isReadOnly;
assert lib.hasSuffix "secrets/beez/default.yaml" (
  toString withSecret.custom.security.sops.secrets.immich_config.sopsFile
);

assert
  removeAttrs withSecret.custom.security.sops.secrets.immich_config [ "sopsFile" ]
  == lib.custom.secrets.containers.appConfig "immich";

# Applications share the host's NAT and keep their own resolver.
assert
  lib.sort lib.lessThan together.networking.nat.internalInterfaces == [
    "ve-flood"
    "ve-immich"
  ];
assert resolve together.containers.flood == lib.custom.dns.resolvedSettings;
assert resolve together.containers.immich == { DNS = "10.0.0.53"; };

# A disabled application contributes nothing, and `nat = false` offers no
# interface to set.
assert !(defaults.containers ? immich);
assert !(defaults.custom.containers.authelia ? externalInterface);

# Old names still work, and say what to use instead.
assert lib.all (name: viaOldNames.custom.services.${name}.enable) relocated;
assert lib.all (
  name: lib.any (lib.hasInfix "custom.services.${name}") viaOldNames.warnings
) relocated;
assert priorities.custom.services.nfs.enable;
assert priorities.custom.services.nfs.filesystems == [ ];
assert !priorities.custom.services.ups.enable;
assert !priorities.custom.services.loki.enable;
assert priorities.custom.services.restic.telegram.enable;
runCommand "container-plumbing-test" { } ''touch "$out"''
