set -euo pipefail
export SYS_FLAKE=$TMPDIR
export PATH="$TMPDIR:$PATH"
# Exercise the packaged command and its actual remote script without networking.
cat >ssh <<'SCRIPT'
#!/usr/bin/env bash
set -eu
shift
while [[ $1 == -o ]]; do shift 2; done
echo "$1" >>"$TMPDIR/hosts"
[[ "$1" != "${offline:-}" ]] || exit 255
shift
sed "s|^metrics=.*|metrics=$TMPDIR|" | "$@"
SCRIPT
cat >systemctl <<'SCRIPT'
#!/usr/bin/env bash
case "$1" in
  is-active) [[ "$3" == container@jellyfin.service ]] ;;
  --failed) echo -n "${failed:-}" ;;
  list-units) echo container@immich.service ;;
  *) exit 2 ;;
esac
SCRIPT
cat >nix <<'SCRIPT'
#!/usr/bin/env bash
case "$1 $2" in
  'build --no-link') echo /nix/store/candidate ;;
  'path-info -r') echo "/nix/store/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa-$(basename "$3")" ;;
  *) exit 2 ;;
esac
SCRIPT
cat >sudo <<'SCRIPT'
#!/usr/bin/env bash
[[ $1 == -n && $2 == journalctl ]] || exit 2
echo "$*"
SCRIPT
for command in getent nixos-version curl zpool; do
  cat >"$command" <<'SCRIPT'
#!/usr/bin/env bash
case "$(basename "$0")" in
  getent) echo '192.168.89.207 STREAM home.sbulav.ru' ;;
  nixos-version) echo 26.11 ;;
  zpool) echo ONLINE ;;
  curl)
    case "$*" in
      *jellyfin*) echo Healthy ;;
      *) echo '{"res":"pong","database":"ok"}' ;;
    esac ;;
esac
SCRIPT
done
chmod +x ssh systemctl nix sudo getent nixos-version curl zpool
patchShebangs "$TMPDIR"
now=$(date +%s)
cat > zanoza_backup.prom <<METRICS
zanoza_backup_monitor_last_run_timestamp_seconds $now
zanoza_backup_monitor_healthy 1
zanoza_backup_job_snapshot_timestamp_seconds{job="immich"} $now
zanoza_backup_job_fresh{job="immich"} 1
zanoza_backup_dump_timestamp_seconds{job="immich"} $now
METRICS
cat > zanoza_backup_verify.prom <<METRICS
zanoza_backup_verify_last_run_timestamp_seconds $now
zanoza_backup_verify_healthy 1
zanoza_backup_verify_success{step="restore",job="immich"} 1
zanoza_backup_verify_success{step="database",job="immich"} 1
METRICS
sys status >status
grep -F 'ZFS tank' status
grep -F 'Immich SQL restore' status
sys backups >backups
grep 'immich snapshot .*OK' backups
sys doctor zanoza >doctor
grep 'container@immich.service' doctor
grep 'Jellyfin .*OK' doctor
sys logs -f jellyfin | grep -F -- '-M jellyfin -n 80 --no-pager -f'
sys logs prometheus beez | grep -F -- '-u prometheus'
sys diff beez >changes
grep '^+candidate' changes
grep '^-current-system' changes
if failed=failed.service sys status zanoza; then exit 1; fi
if offline=zanoza sys status >partial; then exit 1; fi
grep -F 'beez' partial
sed -i 's/job="immich"} 1$/job="immich"} 0/' zanoza_backup_verify.prom
if sys backups >bad; then exit 1; fi
grep 'Immich SQL restore .*FAILED' bad
sed -i '/step="database"/d' zanoza_backup_verify.prom
sed -i '/monitor_last_run/s/ [0-9]*$/ 1/' zanoza_backup.prom
if sys backups >stale; then exit 1; fi
grep 'Backup monitor .*UNKNOWN' stale
grep 'Immich SQL restore .*UNKNOWN' stale
: >hosts
if sys logs 'bad;command'; then exit 1; fi
if sys doctor '-oProxyCommand=bad'; then exit 1; fi
if sys status unknown; then exit 1; fi
[[ ! -s hosts ]]
touch "$out"
