# NixOS and Darwin hosts from systems/<system>/<host>, and Home Manager homes
# from homes/<system>/<user>@<host>. Each home is built twice: inside its host
# and standalone.
{
  inputs,
  root,
  lib,
  namespace,
  discover,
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

  # { "<name>" = { name, system, path }; } from <dir>/<system>/<name>.
  bySystem =
    dir:
    # A name used on two systems is an error instead of one replacing the other.
    lib.foldl' lib.attrsets.unionOfDisjoint { } (
      lib.mapAttrsToList (
        system: _:
        lib.mapAttrs (name: path: { inherit name system path; }) (discover.children (dir + "/${system}"))
      ) (lib.filterAttrs (_: type: type == "directory") (builtins.readDir dir))
    );

  hosts = bySystem (root + "/systems");
  homes = lib.mapAttrs (
    name: home:
    let
      parts = lib.splitString "@" name;
      hostSystem = hosts.${lib.last parts}.system;
    in
    assert lib.assertMsg (
      home.system == hostSystem
    ) "homes/${home.system}/${name}: its host is in systems/${hostSystem}";
    home
    // {
      user = lib.head parts;
      host = lib.last parts;
    }
  ) (bySystem (root + "/homes"));

  formatOf = system: if lib.hasSuffix "-darwin" system then "darwin" else "linux";

  homeModules = lib.attrValues modules.home;
  sopsHomeModules = [
    sops-nix.homeManagerModules.sops
    (root + "/modules/shared/security/sops")
  ];

  modulesOfHome = home: [
    home.path
    { _module.args = { inherit (home) user; }; }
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
    {
      name,
      system,
      path,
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
          nixpkgs.hostPlatform = lib.mkDefault system;
          system.configurationRevision = lib.mkIf (self ? rev) self.rev;
        }
        path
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
            users = lib.mapAttrs' (_: home: lib.nameValuePair home.user { imports = modulesOfHome home; }) (
              lib.filterAttrs (_: home: home.host == name) homes
            );
          };
        }
        ./nix-inputs.nix
      ];
    };

  hostsOf = format: lib.filterAttrs (_: host: formatOf host.system == format) hosts;

  nixosConfigurations = lib.mapAttrs (_: buildHost) (hostsOf "linux");
  darwinConfigurations = lib.mapAttrs (_: buildHost) (hostsOf "darwin");

  buildHome =
    home:
    let
      osConfig = (nixosConfigurations // darwinConfigurations).${home.host}.config;
    in
    home-manager.lib.homeManagerConfiguration {
      inherit lib;
      pkgs = pkgsFor.${home.system};
      modules = modulesOfHome home ++ homeModules ++ sopsHomeModules;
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
