# Builds the flake's outputs from the directory layout under `root`.
{ inputs, root }:
let
  namespace = "custom";

  # nixpkgs 26.11 throws on x86_64-darwin.
  systems = [
    "x86_64-linux"
    "aarch64-linux"
    "aarch64-darwin"
  ];

  discover = import ./discover.nix { inherit (inputs.nixpkgs) lib; };

  lib = import ./lib.nix {
    inherit
      inputs
      root
      namespace
      discover
      ;
  };

  modules = lib.genAttrs [ "nixos" "darwin" "home" ] (
    kind: discover.tree (root + "/modules/${kind}")
  );

  packages = import ./packages.nix {
    inherit
      inputs
      root
      lib
      namespace
      systems
      discover
      ;
  };

  hosts = import ./hosts.nix {
    inherit
      inputs
      root
      lib
      namespace
      discover
      modules
      ;
    inherit (packages) pkgsFor nixpkgsModule;
  };
in
{
  lib = lib.${namespace};

  # Plain paths. They expect the module arguments that hosts.nix passes.
  nixosModules = modules.nixos;
  darwinModules = modules.darwin;
  homeModules = modules.home;

  inherit (packages)
    checks
    devShells
    formatter
    overlays
    ;
  packages = lib.recursiveUpdate packages.packages hosts.homePackages;

  inherit (hosts) nixosConfigurations darwinConfigurations homeConfigurations;
  deploy = lib.${namespace}.mkDeploy { inherit (inputs) self; };
}
