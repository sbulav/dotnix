{
  options,
  config,
  lib,
  pkgs,
  inputs,
  ...
}:
with lib;
with lib.custom;
let
  cfg = config.custom.desktop.addons.hyprland-utils;
in
{
  options.custom.desktop.addons.hyprland-utils = with types; {
    enable = mkBoolOpt false "Whether or not to add support for hyprland.";
  };

  config = mkIf cfg.enable {
    # Required as deps
    programs.hyprland = {
      enable = true;
      withUWSM = true;
      xwayland.enable = true;
    };

    environment.systemPackages = with pkgs; [
      # hyprland
      # hyprland-protocols
      hyprpicker

      wlroots
      wl-clipboard

      grim
      slurp
      networkmanagerapplet

      adwaita-qt
      adwaita-qt6
      adwaita-icon-theme
      # GTK3 Adwaita-dark (gtk-3.0/settings.ini); regreet stopped installing it in 26.11.
      gnome-themes-extra
      gnome-tweaks
    ];

    environment.sessionVariables = {
      GSETTINGS_SCHEMA_DIR = "${pkgs.gsettings-desktop-schemas}/share/gsettings-schemas/${pkgs.gsettings-desktop-schemas.name}/glib-2.0/schemas";
      XDG_SESSION_TYPE = "wayland";
      NIXOS_OZONE_WL = "1";
      SDL_VIDEODRIVER = "wayland";
      CLUTTER_BACKEND = "wayland";
      XDG_CURRENT_DESKTOP = "Hyprland";
      XDG_SESSION_DESKTOP = "Hyprland";
      XDG_SCREENSHOTS_DIR = "~/Pictures/Screenshots";
    };
    services.xserver = {
      enable = true;
    };
    services = {
      # Enable touchpad support (enabled default in most desktopManager).
      libinput.enable = true;
      displayManager = {
        defaultSession = "hyprland-uwsm";
      };
    };
  };
}
