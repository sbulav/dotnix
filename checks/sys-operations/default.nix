{
  runCommand,
  callPackage,
  bash,
  jq,
  shellcheck,
  ...
}:
runCommand "sys-operations-test"
  {
    nativeBuildInputs = [
      (callPackage ../../packages/sys { })
      bash
      jq
      shellcheck
    ];
  }
  ''
    shellcheck -s bash ${../../packages/sys/server.sh} ${../../packages/sys/operations.sh}
    ${builtins.readFile ./test.sh}
  ''
