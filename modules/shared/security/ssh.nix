{ config, lib, ... }:
let
  cfg = config.custom.user;
  declared = config.users.users.${cfg.name}.openssh.authorizedKeys.keys;
in
{
  options.custom.user.sshKeys = lib.mkOption {
    type = lib.types.listOf lib.types.str;
    default = lib.custom.sshKeys.personal;
    description = "Personal SSH login keys. Declare automation keys separately on each target host.";
  };

  config = lib.mkIf config.services.openssh.enable {
    users.users.${cfg.name}.openssh.authorizedKeys.keys = cfg.sshKeys;

    assertions = [
      {
        assertion = lib.any (key: builtins.elem key declared) cfg.sshKeys;
        message = "SSH on ${config.networking.hostName} requires a declared personal key for ${cfg.name}.";
      }
    ];
  };
}
