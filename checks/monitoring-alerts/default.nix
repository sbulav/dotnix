{
  lib,
  runCommand,
  prometheus,
  writeText,
  ...
}:
let
  grafanaRules = builtins.fromJSON (
    builtins.readFile ../../modules/nixos/containers/grafana/alerting/rules.json
  );
  queries = lib.concatMap (
    rule:
    map (query: {
      record = "migration_check_${lib.replaceStrings [ "-" ] [ "_" ] rule.uid}_${query.refId}";
      expr = query.model.expr;
    }) (builtins.filter (query: query.model ? expr && query.datasourceUid != "__expr__") rule.data)
  ) grafanaRules;
  rules = writeText "monitoring-alert-queries.json" (
    builtins.toJSON {
      groups = [
        {
          name = "monitoring-alert-query-syntax";
          rules = queries;
        }
      ];
    }
  );
  query =
    uid: (lib.findFirst (rule: rule.uid == uid) (throw "Missing Grafana rule ${uid}") grafanaRules);
  queryA =
    uid:
    (lib.findFirst (item: item.refId == "A") (throw "Missing query A in ${uid}") (query uid).data)
    .model.expr;
  hwmonLabels = ''host="beez",job="node",chip="thermal_thermal_zone1"'';
  hwmonSensor = ''node_hwmon_temp_celsius{${hwmonLabels},sensor="temp1"}'';
  smartLabels = ''host="beez",job="smartctl",device="nvme0n1"'';
  smartTemperature =
    temperature_type:
    ''smartctl_device_temperature{${smartLabels},temperature_type="${temperature_type}"}'';
  sensorTests = writeText "monitoring-sensor-tests.json" (
    builtins.toJSON {
      evaluation_interval = "1m";
      tests = [
        {
          interval = "1m";
          input_series = [
            {
              series = hwmonSensor;
              values = "70 90";
            }
            {
              series = ''node_hwmon_chip_names{${hwmonLabels},chip_name="acpitz"}'';
              values = "1 1";
            }
            {
              series = ''node_hwmon_chip_names{${hwmonLabels},chip_name="iwlwifi_1"}'';
              values = "1 1";
            }
            {
              series = smartTemperature "current";
              values = "42 67";
            }
            {
              series = smartTemperature "op_limit_max";
              values = "80 80";
            }
            {
              series = smartTemperature "critical_limit_max";
              values = "85 85";
            }
          ];
          promql_expr_test = [
            {
              expr = queryA "feajrd3x0wzk0b";
              eval_time = "1m";
              exp_samples = [
                {
                  labels = hwmonSensor;
                  value = 90;
                }
              ];
            }
            {
              expr = queryA "aeajokfuiswzke";
              eval_time = "0m";
              exp_samples = [
                {
                  labels = ''{host="beez",device="nvme0n1"}'';
                  value = 42;
                }
              ];
            }
            {
              expr = queryA "aeajokfuiswzke";
              eval_time = "1m";
              exp_samples = [
                {
                  labels = ''{host="beez",device="nvme0n1"}'';
                  value = 67;
                }
              ];
            }
          ];
        }
        {
          interval = "1m";
          input_series = [
            {
              series = ''up{job="smartctl",host="beez"}'';
              values = "1 1 0";
            }
            {
              series = "smartctl_device{${smartLabels}}";
              values = "1 stale _";
            }
            {
              series = ''up{job="smartctl",host="zanoza"}'';
              values = "1 1 1";
            }
          ]
          ++
            map
              (device: {
                series = ''smartctl_device{job="smartctl",host="zanoza",device="${device}"}'';
                values = if device == "sdd" then "1 stale _" else "1 1 1";
              })
              [
                "nvme0n1"
                "sda"
                "sdb"
                "sdc"
                "sdd"
              ];
          promql_expr_test = [
            {
              expr = queryA "feaqoutpe914wa";
              eval_time = "0m";
              exp_samples = [
                {
                  labels = ''{host="beez"}'';
                  value = 0;
                }
                {
                  labels = ''{host="zanoza"}'';
                  value = 0;
                }
              ];
            }
            {
              expr = queryA "feaqoutpe914wa";
              eval_time = "1m";
              exp_samples = [
                {
                  labels = ''{host="beez"}'';
                  value = -1;
                }
                {
                  labels = ''{host="zanoza"}'';
                  value = -1;
                }
              ];
            }
            {
              expr = queryA "feaqoutpe914wa";
              eval_time = "2m";
              exp_samples = [
                {
                  labels = ''{host="zanoza"}'';
                  value = -1;
                }
              ];
            }
          ];
        }
      ];
    }
  );
in
runCommand "monitoring-alert-queries" { nativeBuildInputs = [ prometheus.cli ]; } ''
  promtool check rules ${rules}
  promtool test rules ${sensorTests}
  touch "$out"
''
