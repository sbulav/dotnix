{
  writeShellApplication,
  coreutils,
  gzip,
  jq,
  postgresql_16,
  restic,
}:
let
  # Match zanoza's Immich container, including the indexes in its SQL dump.
  postgres = postgresql_16.withPackages (ps: [
    ps.pgvector
    ps.vectorchord
  ]);
in
{
  inherit postgres;
  select = writeShellApplication {
    name = "immich-select-dump";
    runtimeInputs = [
      coreutils
      jq
      restic
    ];
    text = builtins.readFile ./select-dump.sh;
  };
  replay = writeShellApplication {
    name = "immich-replay-dump";
    runtimeInputs = [
      coreutils
      gzip
      postgres
    ];
    text = builtins.readFile ./replay-dump.sh;
  };
}
