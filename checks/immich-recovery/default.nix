{
  runCommand,
  callPackage,
  restic,
  gzip,
  ...
}:
let
  recovery =
    callPackage ../../modules/nixos/services/zanoza-external-monitoring/immich-recovery.nix
      { };
in
runCommand "immich-recovery-test" {
  nativeBuildInputs = [
    recovery.postgres
    recovery.select
    recovery.replay
    restic
    gzip
  ];
} (builtins.readFile ./test.sh)
