# Sent over stdin to the selected NixOS host. No checkout or sys install needed.
set -euo pipefail
export LC_ALL=C
mode=$1 host=$2
metrics=/var/lib/node_exporter/textfile_collector

backups() {
  # Evaluate age now so a stopped timer cannot leave a green result forever.
  awk -v now="$(date +%s)" -v detail="$1" '
    function label(field, key, value) {
      value = field
      sub(".*" key "=\"", "", value)
      sub("\".*", "", value)
      return value
    }
    function summary(title, stamp, limit, healthy, age, state) {
      age = now - stamp
      if (!stamp || age < 0 || age > limit || healthy == "") state = "UNKNOWN (missing or stale)"
      else if (healthy != 1) state = "FAILED"
      else state = "OK"
      if (state != "OK") bad = 1
      printf "  %-22s %s", title, state
      if (stamp && age >= 0) printf "  (%.1fh ago)", age / 3600
      print ""
    }
    $1 == "zanoza_backup_monitor_last_run_timestamp_seconds" { checked = $2 }
    $1 == "zanoza_backup_monitor_healthy" { fresh = $2 }
    $1 == "zanoza_backup_verify_last_run_timestamp_seconds" { verified = $2 }
    $1 == "zanoza_backup_verify_healthy" { passed = $2 }
    /^zanoza_backup_job_snapshot_timestamp_seconds\{/ { snapshots[label($1,"job")] = $2 }
    /^zanoza_backup_job_fresh\{/ { ok[label($1,"job")] = $2 }
    /^zanoza_backup_dump_timestamp_seconds\{job="immich"\}/ { dump = $2 }
    /^zanoza_backup_verify_success\{/ {
      step = label($1,"step")
      job = label($1,"job")
      if (step == "database" && job == "immich") replay = $2
      if (detail && job != "" && step == "restore") restored[job] = $2
    }
    END {
      summary("Backup monitor", checked, 5400, fresh)
      summary("Weekly verification", verified, 8*86400, passed)
      summary("Immich SQL dump", dump, 36*3600, 1)
      summary("Immich SQL restore", replay == "" ? 0 : verified, 8*86400, replay)
      if (detail) {
        for (job in snapshots) summary(job " snapshot", snapshots[job], 36*3600, ok[job])
        for (job in restored) summary(job " restore", verified, 8*86400, restored[job])
      }
      exit bad
    }
  ' "$metrics/zanoza_backup.prom" "$metrics/zanoza_backup_verify.prom"
}

check_endpoint() {
  local name=$1 url=$2 expected=$3
  # A redirect or a login page must not count as a successful application probe.
  if curl --fail --silent --show-error --max-time 6 "$url" | jq -e "$expected" >/dev/null; then
    printf '  %-22s OK\n' "$name"
  else
    printf '  %-22s FAILED\n' "$name"
    return 1
  fi
}

report() {
  local detail=$1 failed space pool dns result=0
  failed=$(systemctl --failed --no-legend --plain --no-pager) || return 1
  space=$(df -h --output=avail / | tail -1) || return 1
  printf '%s  %s  root free %s\n' "$host" "$(nixos-version)" "$space"
  if [[ -n "$failed" ]]; then
    printf '  FAILED units\n%s\n' "$failed"
    result=1
  else
    printf '  No failed systemd units\n'
  fi
  if dns=$(timeout 5 getent ahostsv4 home.sbulav.ru); then
    printf '  DNS home.sbulav.ru    %s\n' "${dns%% *}"
  else
    printf '  DNS lookup failed\n'
    result=1
  fi
  if [[ "$host" == zanoza ]]; then
    pool=$(timeout 8 zpool list -H -o health tank) || pool=UNKNOWN
    printf '  ZFS tank              %s\n' "$pool"
    [[ "$pool" == ONLINE ]] || result=1
    if (( detail )); then
      timeout 8 zpool status tank || result=1
      check_endpoint Immich https://immich.sbulav.ru/api/server/ping '.res == "pong"' || result=1
      if [[ $(curl -fsS --max-time 6 https://jellyfin.sbulav.ru/health) == Healthy ]]; then
        printf '  Jellyfin               OK\n'
      else
        printf '  Jellyfin               FAILED\n'
        result=1
      fi
    fi
  else
    backups "$detail" || result=1
    if (( detail )); then
      check_endpoint Grafana https://grafana.sbulav.ru/api/health '.database == "ok"' || result=1
    fi
  fi
  if (( detail )); then
    printf '\nContainers\n'
    systemctl list-units --all --no-pager 'container@*.service' || result=1
    printf '\nLocal storage\n'
    df -hl || result=1
    printf '\nErrors from this boot\n'
    sudo -n journalctl -b -p err -n 20 --no-pager || result=1
  fi
  return "$result"
}

case "$mode" in
  status) report 0 ;;
  doctor) report 1 ;;
  backups) backups 1 ;;
  closure) nix path-info -r /run/current-system ;;
  logs)
    unit=$3
    args=(-n 80 --no-pager)
    if [[ "$4" == follow ]]; then args+=(-f); fi
    if systemctl is-active --quiet "container@$unit.service"; then
      exec sudo -n journalctl -M "$unit" "${args[@]}"
    fi
    if [[ -d "/var/lib/nixos-containers/$unit" ]]; then unit="container@$unit"; fi
    exec sudo -n journalctl -u "$unit" "${args[@]}"
    ;;
  *) exit 2 ;;
esac
