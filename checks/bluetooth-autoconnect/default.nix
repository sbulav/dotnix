{
  runCommand,
  jq,
  shellcheck,
  ...
}:
runCommand "bluetooth-autoconnect-test"
  {
    nativeBuildInputs = [
      jq
      shellcheck
    ];
    service = ../../modules/nixos/hardware/bluetoothmy/autoconnect.sh;
  }
  ''
    shellcheck -s bash "$service" ${./test.sh}
    bash ${./test.sh}
    touch "$out"
  ''
