# Each host has one Home Manager profile, built both embedded and standalone.
{
  inputs,
  root,
  lib,
  namespace,
  modules,
  pkgsFor,
  nixpkgsModule,
}:
let
  inherit (inputs)
    home-manager
    nix-index-database
    self
    sops-nix
    ;

  hostsDir = root + "/hosts";
  inventory = import hostsDir;
  directories = builtins.attrNames (
    lib.filterAttrs (_: type: type == "directory") (builtins.readDir hostsDir)
  );
  missing = lib.subtractLists directories (builtins.attrNames inventory);
  unlisted = lib.subtractLists (builtins.attrNames inventory) directories;
  hosts =
    assert lib.assertMsg (
      missing == [ ]
    ) "Missing host directories in hosts/: ${lib.concatStringsSep ", " missing}";
    assert lib.assertMsg (
      unlisted == [ ]
    ) "Hosts missing from hosts/default.nix: ${lib.concatStringsSep ", " unlisted}";
    lib.mapAttrs (name: host: host // { inherit name; }) inventory;

  homes = lib.mapAttrs' (name: host: lib.nameValuePair "${host.user}@${name}" host) hosts;

  formatOf = system: if lib.hasSuffix "-darwin" system then "darwin" else "linux";

  homeModules = lib.attrValues modules.home;
  sopsHomeModules = [
    sops-nix.homeManagerModules.sops
    (root + "/modules/shared/security/sops")
  ];

  modulesOfHome = host: [
    (hostsDir + "/${host.name}/home.nix")
    { _module.args = { inherit (host) user; }; }
  ];

  platforms = {
    linux = {
      build = lib.nixosSystem;
      modules = lib.attrValues modules.nixos ++ [
        sops-nix.nixosModules.sops
        nix-index-database.nixosModules.nix-index
        home-manager.nixosModules.home-manager
      ];
    };
    darwin = {
      build = args: inputs.darwin.lib.darwinSystem (args // { inherit lib; });
      modules = lib.attrValues modules.darwin ++ [
        sops-nix.darwinModules.default
        home-manager.darwinModules.home-manager
      ];
    };
  };

  buildHost =
    host@{
      name,
      system,
      user,
    }:
    let
      format = formatOf system;
      platform = platforms.${format};
      specialArgs = {
        inherit
          inputs
          namespace
          format
          system
          ;
        host = name;
        target = system;
      };
    in
    platform.build {
      inherit specialArgs;
      modules = [
        nixpkgsModule
        {
          networking.hostName = name;
          custom.user.name = user;
          nixpkgs.hostPlatform = lib.mkDefault system;
          system.configurationRevision = lib.mkIf (self ? rev) self.rev;
        }
        (hostsDir + "/${name}/system.nix")
      ]
      ++ platform.modules
      ++ [
        {
          home-manager = {
            useGlobalPkgs = lib.mkDefault true;
            extraSpecialArgs = specialArgs;
            # Reversed, because list options such as home.packages merge in
            # module order and embedded homes have always listed them this way.
            sharedModules = lib.reverseList homeModules ++ sopsHomeModules;
            users.${user}.imports = modulesOfHome host;
          };
        }
        ./nix-inputs.nix
      ];
    };

  hostsOf = format: lib.filterAttrs (_: host: formatOf host.system == format) hosts;

  nixosConfigurations = lib.mapAttrs (_: buildHost) (hostsOf "linux");
  darwinConfigurations = lib.mapAttrs (_: buildHost) (hostsOf "darwin");

  buildHome =
    host:
    let
      osConfig = (nixosConfigurations // darwinConfigurations).${host.name}.config;
    in
    home-manager.lib.homeManagerConfiguration {
      inherit lib;
      pkgs = pkgsFor.${host.system};
      modules = modulesOfHome host ++ homeModules ++ sopsHomeModules;
      extraSpecialArgs = osConfig.home-manager.extraSpecialArgs // {
        inherit osConfig;
        systemConfig = osConfig;
      };
    };

  homeConfigurations = lib.mapAttrs (_: buildHome) homes;
in
{
  inherit nixosConfigurations darwinConfigurations homeConfigurations;

  # Standalone homes as packages: { <system>."homeConfigurations-<name>" = …; }
  homePackages = lib.foldl' lib.recursiveUpdate { } (
    lib.mapAttrsToList (name: home: {
      ${home.system}."homeConfigurations-${name}" = homeConfigurations.${name}.activationPackage;
    }) homes
  );
}
