{ lib, ... }:
with lib;
rec {
  mkOpt =
    type: default: description:
    mkOption { inherit type default description; };

  mkOpt' = type: default: mkOpt type default null;

  mkBoolOpt = mkOpt types.bool;

  mkBoolOpt' = mkOpt' types.bool;

  enabled = {
    enable = true;
  };

  disabled = {
    enable = false;
  };

  # Aliases for a service whose options moved from `<namespace>.containers.<name>`
  # to `<namespace>.services.<name>`; `options` are dotted paths below that.
  # One alias per option: renaming the whole group nests priorities, so
  # `mkDefault` or `mkForce` on an old name would fail to evaluate.
  mkRenamedFromContainers =
    namespace: name: options:
    map (
      option:
      let
        path = splitString "." option;
      in
      mkRenamedOptionModule
        (
          [
            namespace
            "containers"
            name
          ]
          ++ path
        )
        (
          [
            namespace
            "services"
            name
          ]
          ++ path
        )
    ) options;
}
