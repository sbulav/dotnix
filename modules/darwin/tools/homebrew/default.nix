{
  config,
  lib,
  ...
}:
with lib;
with lib.custom;
let
  cfg = config.custom.tools.homebrew;
in
{
  options.custom.tools.homebrew = {
    enable = mkBoolOpt false "Whether to enable Homebrew management.";
  };

  config = mkIf cfg.enable {
    homebrew = {
      enable = true;

      global.brewfile = true;

      onActivation = {
        autoUpdate = true;
        cleanup = "uninstall";
        upgrade = true;
      };

      casks = [
        "tinycast"
        "xnviewmp"
        "colemak-dh"
      ];
    };

    # Collect clipboard history before the first launcher shortcut.
    home-manager.users.${config.custom.user.name}.launchd.agents.tinycast = {
      enable = true;
      config = {
        ProgramArguments = [
          "/usr/bin/open"
          "-g"
          "-j"
          "-a"
          "Tinycast"
        ];
        RunAtLoad = true;
      };
    };
  };
}
