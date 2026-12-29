# Host-side plumbing shared by the private-network application containers:
# addresses, outbound NAT, the in-container resolver and read-only secret mounts.
#
# Import it once per application. The application keeps everything a reader needs
# to understand it: routes, data mounts, firewall ports, service settings and its
# stateVersion. An application that needs different plumbing (AdGuard is itself
# the resolver) writes its own instead of growing a flag here.
{
  # Container name, which is also the `custom.containers.<name>` option path.
  name,
  localAddress,
  hostAddress ? "172.16.64.10",
  # Masquerade the container's traffic out of `externalInterface`. An application
  # with `nat = false` gets no `externalInterface` option.
  nat ? true,
  # Secret name -> template from `lib.custom.secrets`. Each one is read from the
  # application's `secret_file` and mounted read-only at its host path. Declare a
  # secret only the host uses, or a conditional one, in the application.
  secrets ? { },
}:
{
  config,
  lib,
  namespace,
  ...
}:
let
  inherit (lib) mkIf mkMerge optionalAttrs;
  inherit (lib.custom) mkOpt;
  inherit (lib.types) attrs str;

  cfg = config.${namespace}.containers.${name};
in
{
  options.${namespace}.containers.${name} = {
    hostAddress = mkOpt str hostAddress "With privateNetwork, which address to use on the host";
    localAddress = mkOpt str localAddress "With privateNetwork, which address to use in the container";
    resolverSettings =
      mkOpt attrs lib.custom.dns.resolvedSettings
        "The container's systemd-resolved `Resolve` section. Setting it replaces the household default";
  }
  // optionalAttrs nat {
    externalInterface =
      mkOpt str "enp3s0"
        "Host interface used for NAT. A host has one, so every container on it must agree";
  };

  config = mkIf cfg.enable (mkMerge [
    {
      custom.security.sops.secrets = lib.mapAttrs (
        _name: template: template // { sopsFile = lib.snowfall.fs.get-file cfg.secret_file; }
      ) secrets;

      containers.${name} = {
        privateNetwork = true;
        # Need to add 172.16.64.0/18 on router
        inherit (cfg) hostAddress localAddress;

        bindMounts = lib.mapAttrs' (
          secret: _template: lib.nameValuePair config.sops.secrets.${secret}.path { isReadOnly = true; }
        ) secrets;

        config = _: {
          # systemd-resolved instead of the host's resolv.conf:
          # https://github.com/NixOS/nixpkgs/issues/162686
          networking.useHostResolvConf = false;
          services.resolved = {
            enable = true;
            settings.Resolve = cfg.resolverSettings;
          };
        };
      };
    }

    (optionalAttrs nat {
      networking.nat = {
        enable = true;
        internalInterfaces = [ "ve-${name}" ];
        inherit (cfg) externalInterface;
      };
    })
  ]);
}
