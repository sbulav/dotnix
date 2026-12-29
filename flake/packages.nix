# Package sets and everything built from them: packages, checks, shells, the
# formatter and the overlays.
{
  inputs,
  root,
  lib,
  namespace,
  systems,
  discover,
}:
let
  config.allowUnfree = true;

  callAll =
    pkgs: paths:
    let
      scope = pkgs.newScope {
        inherit inputs lib namespace;
        inherit (pkgs.stdenv.hostPlatform) system;
      };
    in
    lib.mapAttrs (_: path: scope path { }) paths;

  packagePaths = discover.children (root + "/packages");

  overlays = [
    (final: prev: {
      ${namespace} = (prev.${namespace} or { }) // callAll final packagePaths;
    })
    (final: _prev: {
      unstable = import inputs.unstable {
        inherit (final.stdenv.hostPlatform) system;
        inherit config;
      };
    })
  ];

  pkgsFor = lib.genAttrs systems (system: import inputs.nixpkgs { inherit system config overlays; });

  perSystem = f: lib.mapAttrs (_: f) pkgsFor;

  # Exported overlays reuse the packages built here instead of rebuilding them
  # against the consumer's nixpkgs.
  exportPackages = names: _final: prev: {
    ${namespace} =
      (prev.${namespace} or { })
      // lib.getAttrs names pkgsFor.${prev.stdenv.hostPlatform.system}.${namespace};
  };
in
{
  inherit pkgsFor;

  # Hosts evaluate nixpkgs themselves because some set `nixpkgs.config`.
  nixpkgsModule.nixpkgs = { inherit config overlays; };

  packages = perSystem (
    pkgs:
    lib.filterAttrs (_: lib.meta.availableOn pkgs.stdenv.hostPlatform) (
      lib.getAttrs (lib.attrNames packagePaths) pkgs.${namespace}
    )
  );
  checks = perSystem (pkgs: callAll pkgs (discover.children (root + "/checks")));
  devShells = perSystem (pkgs: callAll pkgs (discover.children (root + "/shells")));
  formatter = perSystem (pkgs: pkgs.nixfmt-tree);

  overlays = {
    default = exportPackages (lib.attrNames packagePaths);
  }
  // lib.mapAttrs' (
    name: _: lib.nameValuePair "package/${name}" (exportPackages [ name ])
  ) packagePaths;
}
