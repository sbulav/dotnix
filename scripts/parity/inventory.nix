# Applied to a flake's outputs by parity.py, one group per `nix eval`:
#   nix eval REF#. --json --apply '(<this file>) "<group>" "<name>"'
# Every derivation is reported as its drvPath, or null when its evaluation
# throws, so a failure that was there before still compares as unchanged.
group: name: flake:
let
  inherit (builtins)
    attrNames
    functionArgs
    isAttrs
    isFunction
    listToAttrs
    mapAttrs
    seq
    tryEval
    ;

  attempt =
    value:
    let
      result = tryEval (seq value value);
    in
    if result.success then result.value else null;

  isDerivation = value: isAttrs value && value.type or null == "derivation";

  # Which outputs a system has must not hide behind a failing derivation.
  drvPaths = mapAttrs (_: value: attempt value.drvPath);

  optionNames =
    prefix: set:
    builtins.concatMap (
      key:
      let
        value = attempt set.${key};
        path = if prefix == "" then key else "${prefix}.${key}";
      in
      if key == "_module" || !isAttrs value then
        [ ]
      else if value._type or null == "option" then
        [ path ]
      else
        optionNames path value
    ) (attrNames set);

  hosts = (flake.nixosConfigurations or { }) // (flake.darwinConfigurations or { });

  describeModule =
    module:
    if isFunction module then
      {
        kind = "function";
        args = functionArgs module;
      }
    else if isAttrs module then
      {
        kind = "attrs";
        # Snowfall wraps each module and records where it came from.
        file = module._file or null;
      }
    else
      { kind = builtins.typeOf module; };

  groups = {
    # What exists, and which groups there are to ask for.
    outputs = {
      names = attrNames flake;
      hosts = attrNames hosts;
      homes = attrNames (flake.homeConfigurations or { });
      systems = attrNames flake.packages;
      nixosConfigurations = attrNames (flake.nixosConfigurations or { });
      darwinConfigurations = attrNames (flake.darwinConfigurations or { });
      lib = attrNames (flake.lib or { });
      overlays = attrNames (flake.overlays or { });
      nixosModules = mapAttrs (_: describeModule) flake.nixosModules;
      darwinModules = mapAttrs (_: describeModule) flake.darwinModules;
      homeModules = mapAttrs (_: describeModule) flake.homeModules;
    };

    host =
      let
        host = hosts.${name};
        users = host.config.home-manager.users or { };
      in
      {
        drvs = {
          system = host.config.system.build.toplevel.drvPath;
        }
        // listToAttrs (
          map (user: {
            name = "embedded-home/${user}";
            value = users.${user}.home.activationPackage.drvPath;
          }) (attrNames users)
        );
        options = optionNames "" host.options;
        specialArgs = {
          system = attrNames host._module.specialArgs;
          homes = attrNames (host.config.home-manager.extraSpecialArgs or { });
        };
        users = attrNames users;
        stateVersions = {
          system = host.config.system.stateVersion;
          homes = mapAttrs (_: user: user.home.stateVersion) users;
        };
      };

    home =
      let
        home = flake.homeConfigurations.${name};
      in
      {
        drvs.home = home.activationPackage.drvPath;
        options = optionNames "" home.options;
        specialArgs = attrNames home._module.specialArgs;
        inherit (home.config.home) stateVersion username homeDirectory;
      };

    system =
      let
        perSystem = output: flake.${output}.${name} or { };
      in
      {
        packages = drvPaths (perSystem "packages");
        checks = drvPaths (perSystem "checks");
        devShells = drvPaths (perSystem "devShells");
        formatter = drvPaths { formatter = perSystem "formatter"; };
      };

    deploy.nodes = mapAttrs (
      _: node:
      (removeAttrs node [ "profiles" ])
      // {
        profiles = mapAttrs (
          _: profile: (removeAttrs profile [ "path" ]) // { path = attempt profile.path.drvPath; }
        ) node.profiles;
      }
    ) (flake.deploy.nodes or { });

    # Each exported overlay applied on its own to a host's package set, without
    # this flake's packages, so that only what the overlay adds is listed.
    overlay =
      let
        pkgs = hosts.${name}.pkgs;
        available = flake.packages.${pkgs.stdenv.hostPlatform.system};
        packagesOf =
          overlay:
          let
            applied = overlay pkgs (removeAttrs pkgs [ "custom" ]);
          in
          mapAttrs (
            _: value:
            if isDerivation value then
              { drv = attempt value.drvPath; }
            else
              mapAttrs (
                key: package: if available ? ${key} then attempt package.drvPath else "not for this system"
              ) value
          ) applied;
      in
      mapAttrs (_: packagesOf) flake.overlays;
  };
in
groups.${group}
