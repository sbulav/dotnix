# Finds `default.nix` files by location, so adding one needs no registration.
{ lib }:
let
  inherit (builtins) pathExists readDir;
in
{
  # { "<dir>" = <path>; } for the directories right below `root`.
  children =
    root:
    lib.mapAttrs (name: _: root + "/${name}") (
      lib.filterAttrs (name: type: type == "directory" && pathExists (root + "/${name}/default.nix")) (
        readDir root
      )
    );

  # { "<category>/<name>" = <path>; } for every directory at any depth.
  tree =
    root:
    let
      isDefault = path: baseNameOf path == "default.nix";
      nameOf = path: lib.removePrefix "./" (lib.path.removePrefix root (dirOf path));
    in
    lib.listToAttrs (
      map (path: lib.nameValuePair (nameOf path) path) (
        lib.filter isDefault (lib.filesystem.listFilesRecursive root)
      )
    );
}
