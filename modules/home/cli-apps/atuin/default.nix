{
  lib,
  config,
  pkgs,
  namespace,
  osConfig ? { },
  ...
}:
let
  inherit (lib) mkEnableOption mkIf;

  cfg = config.custom.cli-apps.atuin;
in
{
  options.custom.cli-apps.atuin = {
    enable = mkEnableOption "atuin";
  };

  config = mkIf cfg.enable {
    programs.atuin = {
      enable = true;
      # Does not work right now, injecting via fish
      enableBashIntegration = true;
      enableFishIntegration = true;
      enableZshIntegration = true;
      daemon.enable = true;
      settings = {
        auto_sync = true;
        #FIXME:(atuin) move to private server
        sync_address = "https://api.atuin.sh";
        sync_frequency = "30m";
        update_check = false;
        filter_mode = "global";
        invert = false;
        #TODO:(atuin) disable when comfortable
        show_help = true;
        key_path = lib.mkIf config.custom.security.sops.enable config.sops.secrets.atuin_key.path;

        # This came from https://github.com/nifoc/dotfiles/blob/ce5f9e935db1524d008f97e04c50cfdb41317766/home/programs/atuin.nix#L2
        history_filter = [
          "^base64decode"
          "^instagram-dl"
          "^mp4concat"
        ];
      };
    };

    # The daemon reads the sync key at startup — wait for sops to place it.
    systemd.user.services.atuin-daemon =
      lib.mkIf (pkgs.stdenv.hostPlatform.isLinux && config.custom.security.sops.enable)
        {
          Unit = {
            After = [ "sops-nix.service" ];
            Wants = [ "sops-nix.service" ];
          };
        };

    # Use shared SOPS module for secrets
    custom.security.sops = lib.mkIf config.custom.security.sops.enable {
      secrets.atuin_key = {
        path = "${config.home.homeDirectory}/.local/share/atuin/key";
        mode = "0600";
      };
    };
  };
}
