{
  lib,
  runCommand,
  openssh,
  writeText,
  ...
}:
let
  evaluate =
    overrides:
    (lib.evalModules {
      specialArgs = { inherit lib; };
      modules = [
        ../../modules/shared/security/ssh.nix
        ../../modules/nixos/services/ssh
        {
          options = {
            assertions = lib.mkOption {
              type = lib.types.listOf lib.types.attrs;
              default = [ ];
            };
            networking.hostName = lib.mkOption { default = "fixture"; };
            custom.user.name = lib.mkOption { default = "sab"; };
            services.openssh = lib.mkOption {
              type = lib.types.attrs;
              default = {
                enable = false;
              };
            };
            users.users.sab.openssh.authorizedKeys.keys = lib.mkOption {
              type = lib.types.listOf lib.types.str;
              default = [ ];
            };
          };
          config.services.ssh.enable = lib.mkDefault true;
          config.users.users.sab.openssh.authorizedKeys.keys = [ lib.custom.sshKeys.zanoza ];
        }
        overrides
      ];
    }).config;
  passes = cfg: builtins.all (a: a.assertion) (cfg.assertions or [ ]);
  normal = evaluate { };
  noPersonal = {
    custom.user.sshKeys = [ ];
  };
  keys = lib.custom.sshKeys;
  publicKeys = keys.personal ++ [
    keys.fedoraz
    keys.globaldots
    keys.zanoza
  ];
in
assert passes normal;
assert normal.services.openssh.enable;
assert !normal.services.openssh.authorizedKeysInHomedir;
assert normal.services.openssh.settings.AuthenticationMethods == "publickey";
assert normal.services.openssh.settings.PubkeyAuthentication;
assert !normal.services.openssh.settings.PasswordAuthentication;
assert !normal.services.openssh.settings.KbdInteractiveAuthentication;
assert normal.services.openssh.settings.PermitRootLogin == "no";
assert builtins.length keys.personal == 2;
assert lib.all (
  key: builtins.elem key normal.users.users.sab.openssh.authorizedKeys.keys
) keys.personal;
assert !(passes (evaluate noPersonal));
assert
  !(passes (evaluate {
    users.users.sab.openssh.authorizedKeys.keys = lib.mkForce [ keys.zanoza ];
  }));
assert passes (evaluate (noPersonal // { services.ssh.enable = false; }));
runCommand "ssh-access-test" { nativeBuildInputs = [ openssh ]; } ''
  while IFS= read -r key; do
    ssh-keygen -lf - <<<"$key" >/dev/null
  done < ${writeText "public-keys" (lib.concatLines publicKeys)}
  touch "$out"
''
