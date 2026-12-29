{
  config,
  lib,
  namespace,
  pkgs,
  ...
}:
with lib;
with lib.custom;
let
  cfg = config.${namespace}.services.msmtp;
in
{
  options.${namespace}.services.msmtp = with types; {
    enable = mkBoolOpt false "Enable the msmtp email service ;";
    secret_file = mkOpt str "secrets/zanoza/default.yaml" "SOPS secret to get creds from";
  };

  # Runs on the host, not in a container. The old names keep working.
  imports = lib.custom.mkRenamedFromContainers namespace "msmtp" [
    "enable"
    "secret_file"
  ];

  config = mkIf cfg.enable {
    custom.security.sops.secrets = {
      # Use shared email password (same Gmail account as grafana)
      "shared/email-password" = lib.custom.secrets.services.unifiedEmailPassword 1000 // {
        sopsFile = lib.snowfall.fs.get-file "${cfg.secret_file}";
      };
    };
    programs.msmtp = {
      enable = true;
      accounts = {
        gmail = {
          auth = true;
          host = "smtp.gmail.com";
          port = 587;
          tls = true;
          tls_starttls = true;
          from = "ZANOZA-notifications";
          user = "zppfan@gmail.com";
          passwordeval = "${pkgs.coreutils}/bin/cat ${config.sops.secrets."shared/email-password".path}";
        };
      };
      extraConfig = ''
        account default: gmail
      '';
    };

    environment.etc = {
      "aliases" = {
        text = ''
          root: zppfan@gmail.com
        '';
        mode = "0644";
      };
    };
  };
}
