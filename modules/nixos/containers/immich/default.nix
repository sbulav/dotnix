{
  config,
  lib,
  namespace,
  ...
}:
with lib;
with lib.custom;
let
  cfg = config.${namespace}.containers.immich;
in
{
  options.${namespace}.containers.immich = with types; {
    enable = mkBoolOpt false "Enable Immich nixos-container;";
    dataPath = mkOpt str "/tank/immich" "Immich data path on host machine";
    host = mkOpt str "immich.sbulav.ru" "The host to serve Immich on";
    secret_file = mkOpt str "secrets/serverz/default.yaml" "SOPS secret to get creds from";
  };
  imports = [
    (import ../shared/shared-container-plumbing.nix {
      name = "immich";
      localAddress = "172.16.64.109";
      secrets = {
        immich_config = lib.custom.secrets.containers.appConfig "immich";
      };
    })
    (import ../shared/shared-adguard-dns-rewrite.nix {
      inherit (cfg) host;
      rewrite_enabled = cfg.enable;
    })
  ];

  config = mkIf cfg.enable {
    custom.containers.traefik.routes = {
      immich = {
        inherit (cfg) host;
        url = "http://${cfg.localAddress}:2283";
      };
      "allowedips-immich" = {
        service = "immich";
        inherit (cfg) host;
        url = "http://${cfg.localAddress}:2283";
        middlewares = [
          "secure-headers"
          "allow-lan"
        ];
        clientIPs = [
          "172.16.64.0/24"
          "192.168.80.0/20"
        ];
      };
      # TODO: fix this workaround for accessing mobile devices
      # https://github.com/immich-app/immich/discussions/3118
      "bypass-immich" = {
        service = "immich";
        inherit (cfg) host;
        url = "http://${cfg.localAddress}:2283";
        middlewares = [ "secure-headers" ];
        # pathRegexp = "/api/(albums|assets|users|partners)|/api/.well-known/immich|^/api/(auth|oauth|socket.io|sync|assets|server)/";
        pathRegexp = "^/api/|^/.well-known/immich";
      };
    };

    containers.immich = {
      ephemeral = true;
      autoStart = true;

      bindMounts = {
        "/var/lib/immich/" = {
          hostPath = "${cfg.dataPath}/";
          isReadOnly = false;
        };
        "/var/lib/postgresql/" = {
          hostPath = "${cfg.dataPath}/postgresql";
          isReadOnly = false;
        };
        "/photos" = {
          hostPath = "/tank/photos/";
          isReadOnly = false;
        };
      };

      config = _: {
        systemd.tmpfiles.rules = [
          "d /var/lib/immich 750 immich immich -"
          "d /var/lib/postgresql 700 postgres postgres -"
        ];

        services.immich = {
          enable = true;
          host = cfg.localAddress;
          mediaLocation = "/var/lib/immich";
          # Setting settings to null to inject oidc config with client secret from sops
          settings = null;
          environment = {
            IMMICH_ENV = "production";
            IMMICH_TRUSTED_PROXIES = cfg.hostAddress;
            IMMICH_CONFIG_FILE = "${config.sops.secrets."immich_config".path}";
          };
        };

        networking = {
          firewall = {
            enable = true;
            allowedTCPPorts = [ 2283 ];
          };
        };
        system.stateVersion = "24.11";
      };
    };
  };
}
