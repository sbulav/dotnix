{
  options,
  config,
  pkgs,
  lib,
  ...
}:
with lib;
with lib.custom;
let
  cfg = config.custom.user;
  defaultIconFileName = "profile.png";
  defaultIcon = pkgs.stdenvNoCC.mkDerivation {
    name = "default-icon";
    src = ./. + "/${defaultIconFileName}";

    dontUnpack = true;

    installPhase = ''
      cp $src $out
    '';

    passthru = {
      fileName = defaultIconFileName;
    };
  };
  propagatedIcon =
    pkgs.runCommand "propagated-icon" { passthru = { inherit (cfg.icon) fileName; }; }
      ''
        local target="$out/share/icons/user/${cfg.name}"
        mkdir -p "$target"

        cp ${cfg.icon} "$target/${cfg.icon.fileName}"
      '';
in
{
  imports = [ ../../shared/security/ssh.nix ];

  options.custom.user = with types; {
    name = mkOpt str "sab" "The name to use for the user account.";
    fullName = mkOpt str "Sergei Bulavintsev" "The full name of the user.";
    email = mkOpt str "bulavintsev.sergey@gmail.com" "The email of the user.";
    initialPassword =
      mkOpt str "password"
        "The initial password to use when the user is first created.";
    icon = mkOpt (nullOr package) defaultIcon "The profile picture to use for the user.";
    prompt-init = mkBoolOpt true "Whether or not to show an initial message when opening a new shell.";
    extraGroups = mkOpt (listOf str) [ ] "Groups for the user to be assigned.";
    extraOptions = mkOpt attrs { } "Extra options passed to `users.users.<name>`.";
  };

  config = {
    environment.systemPackages = with pkgs; [
      propagatedIcon
    ];

    home = {
      file = {
        "Documents/.keep".text = "";
        "Downloads/.keep".text = "";
        "Music/.keep".text = "";
        "Pictures/.keep".text = "";
        "Pictures/${cfg.icon.fileName or (builtins.baseNameOf cfg.icon)}".source = cfg.icon;
      };
    };

    programs = {
      # nh self-elevates via sudo, so the aliases need none.
      nh = {
        enable = true;
        flake = "/home/${cfg.name}/dotnix";
      };
      fish = {
        enable = true;
        shellAliases = {
          nixup = "nh os switch ~/dotnix";
          nixt = "nh os test ~/dotnix";
          nixclean = "nh clean all --keep 5 --keep-since 7d";
        };
        # interactiveShellInit = "source ~/dotfiles/fish/functions/l.fish";
      };
    };
    users.users.${cfg.name} = {
      isNormalUser = true;
      inherit (cfg) name initialPassword;
      home = "/home/${cfg.name}";
      group = "users";

      shell = pkgs.fish;
      extraGroups = [
        "wheel"
        "audio"
        "sound"
        "video"
        "networkmanager"
        "input"
        "tty"
        "docker"
      ]
      ++ cfg.extraGroups;
    }
    // cfg.extraOptions;
  };
}
