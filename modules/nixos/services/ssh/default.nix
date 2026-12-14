{
  config,
  lib,
  ...
}:
with lib;
with lib.custom;
let
  cfg = config.services.ssh;
in
{
  options.services.ssh = with types; {
    enable = mkBoolOpt false "Enable ssh";
  };

  config = mkIf cfg.enable {
    services.openssh = {
      enable = true;
      ports = [ 22 ];
      # Personal keys come from the shared user module. Automation keys
      # are declared on their target host alongside any restrictions.
      authorizedKeysInHomedir = false;
      settings = {
        PermitRootLogin = "no";
        PubkeyAuthentication = true;
        AuthenticationMethods = "publickey";
        PasswordAuthentication = false;
        KbdInteractiveAuthentication = false;
      };
    };
  };
}
