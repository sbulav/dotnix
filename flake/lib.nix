# nixpkgs' lib plus the helpers in lib/, merged into `lib.custom`. Extending
# it, rather than adding to it with `//`, makes the module systems of NixOS,
# nix-darwin and Home Manager hand the same lib to every module.
{
  inputs,
  root,
  namespace,
  discover,
}:
inputs.nixpkgs.lib.extend (
  lib: _: {
    ${namespace} =
      let
        args = { inherit inputs lib namespace; };
        # Pass each file only what it names, so its other defaults apply.
        load = path: (f: f (builtins.intersectAttrs (builtins.functionArgs f) args)) (import path);
      in
      lib.foldl' lib.recursiveUpdate { } (map load (lib.attrValues (discover.tree (root + "/lib"))));
  }
)
