# Makes a host's Nix use this flake's inputs: `nix run nixpkgs#…` and
# `<nixpkgs>` resolve to the locked revisions. For NixOS and nix-darwin.
{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  # Without `self`, whose path and hash change with every edit.
  linked = removeAttrs inputs [ "self" ];
in
{
  config = lib.mkIf config.system.nix.enable {
    nix = {
      package = lib.mkDefault pkgs.nixVersions.latest;
      extraOptions = "extra-experimental-features = nix-command flakes";
      registry = lib.mapAttrs (_: flake: { inherit flake; }) (
        lib.filterAttrs (_: input: input ? outputs) linked
      );
      nixPath = [ "/etc/nix/inputs" ];
    };

    environment.etc = lib.mapAttrs' (
      name: input: lib.nameValuePair "nix/inputs/${name}" { source = input.outPath; }
    ) linked;
  };
}
