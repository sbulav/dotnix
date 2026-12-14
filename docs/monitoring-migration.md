# Monitoring on beez

For missing metrics, query `up` in Prometheus and filter by `host` and
`job`. Check node and SMART targets separately. An offline desktop is
expected. For a server, compare the affected target with the
[Prometheus configuration](../modules/nixos/containers/prometheus/default.nix)
and check the corresponding exporter on that host.

For missing logs, filter by the same host in Loki. Check
[Alloy](../modules/nixos/services/alloy/default.nix) on the source host and
[Loki](../modules/nixos/containers/loki/default.nix) on beez.

## When zanoza is down

Grafana runs independently on beez. Use local Grafana authentication while
the identity provider is unavailable. If ingress is down, use an SSH tunnel
bound to loopback with the ports from the
[Grafana configuration](../modules/nixos/containers/grafana/default.nix).

Check email delivery independently of Telegram. Compare any missing alerts
with the [provisioned rules](../modules/nixos/containers/grafana/alerting/rules.json).
