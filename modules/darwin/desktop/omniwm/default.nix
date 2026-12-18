{ config, lib, ... }:
let
  cfg = config.custom.desktop.omniwm;
in
{
  options.custom.desktop.omniwm.enable = lib.custom.mkBoolOpt false "Enable OmniWM on macOS.";

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = !config.custom.desktop.aerospace.enable;
        message = "Choose either AeroSpace or OmniWM to manage windows and global shortcuts.";
      }
    ];

    # Both pinned nixpkgs inputs still package 0.8 (TOML). The 0.9.5 cask
    # supports the Luau keymap and rules below.
    homebrew.casks = [ "omniwm" ];

    home-manager.users.${config.custom.user.name} = {
      xdg.configFile = {
        "omniwm/settings.luau".source = ./settings.luau;
        "omniwm/init.luau".source = ./init.luau;
        # The bundled shell profile overrides workspaceBar in settings.luau.
        "omniwm/shell/shell.luau".source = ./shell.luau;
      };

      # Start once per login. Quitting from the menu bar should stick.
      launchd.agents.omniwm = {
        enable = true;
        config = {
          ProgramArguments = [
            "/usr/bin/open"
            "-g"
            "/Applications/OmniWM.app"
          ];
          RunAtLoad = true;
        };
      };
    };
  };
}
