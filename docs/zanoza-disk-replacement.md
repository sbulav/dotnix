# Zanoza disk replacement

Check the live pool layout before starting. A RAIDZ1 vdev can tolerate
only one failed disk. If another member looks unhealthy, stop and assess
recovery options before taking a disk offline.

See the [Grafana alert rules](../modules/nixos/containers/grafana/alerting/rules.json).
Match SMART alerts by serial number and ZFS alerts by persistent device ID.
If only the CRC error count grows, check the SATA cable and port first.

## 1. Identify the failing member

On zanoza:

```sh
zpool status -P tank          # full by-id paths, error counters, scan state
lsblk -o NAME,WWN,SERIAL,MODEL,SIZE
ls -l /dev/disk/by-id/ | grep -E 'wwn-|ata-'
sudo smartctl -x "/dev/disk/by-id/${DISK_ID:?set the whole-disk ID}"
```

Match the vdev name from the alert or `zpool status` (`wwn-0x…-partN`) to its
WWN, and the WWN to the serial in `lsblk` and `smartctl -i`. Write the serial
down: it is what is printed on the disk label and what tells you which drive to
pull.

Decide whether the disk needs replacing. Read errors that `zpool status`
attributes to one disk, together with growing reallocated or pending sectors,
mean replace it. A one-off checksum error with clean SMART can be cleared and
watched (step 6) instead.

## 2. Confirm the backups are fresh

Do not start a resilver without fresh backups: the resilver reads every other
disk in full and is when a second failure is most likely.

The nightly restic jobs (see `modules/nixos/containers/restic/README.md`) push
to beez. Beez checks each job's newest snapshot every 30 minutes and alerts
when one is older than 36 hours. On beez:

```sh
systemctl status zanoza-backup-monitor.service
journalctl -u zanoza-backup-monitor.service -n 50
cat /var/lib/node_exporter/textfile_collector/zanoza_backup.prom
```

`zanoza_backup_job_fresh{job=…}` must be 1 for `opencloud`, `immich` and
`photos`, and `zanoza_backup_monitor_repository_available` must be 1. If a job
is stale, run it on zanoza first (for example
`sudo systemctl start restic-backups-tank_photos.service`; the OpenCloud job
stops the OpenCloud container while it runs) and check again.

## 3. Replace the disk

Verify the replacement disk is empty and large enough with `lsblk` and
`wipefs -n`. Give ZFS the whole new disk so it can partition it.
Use the exact existing member name, including any partition suffix.

Always address disks by `/dev/disk/by-id`, never `sdX`.

If the failing disk is still present and readable, leave it in the pool and
replace it with the new disk in a free bay. ZFS then resilvers from all four
members and the redundancy is kept until it is done:

```sh
zpool replace tank "${OLD_VDEV:?set the old member ID}" "/dev/disk/by-id/${NEW_DISK:?set the new whole-disk ID}"
```

If there is no free bay, take the old disk offline first, swap it, then
replace it by its numeric guid (shown by `zpool status -g tank` once the disk
is gone):

```sh
zpool offline tank "${OLD_VDEV:?set the old member ID}"
# power down, swap the disk, boot
zpool status -g tank
zpool replace tank "${OLD_GUID:?set the old member GUID}" "/dev/disk/by-id/${NEW_DISK:?set the new whole-disk ID}"
```

## 4. Watch the resilver

```sh
zpool status tank              # "resilver in progress", estimated time left
watch -n 60 zpool status tank
```

The pool shows DEGRADED and a `replacing-0` vdev until the resilver finishes,
so the "pool not ONLINE" alert fires during this time; that is expected.
Avoid deploying zanoza and running heavy jobs until it finishes.

## 5. Scrub afterwards

`ZED_SCRUB_AFTER_RESILVER = true` (in
`systems/x86_64-linux/zanoza/hardware-configuration.nix`) starts a scrub
automatically when the resilver completes. Check that it ran and found
nothing:

```sh
zpool status tank              # "scrub repaired 0B … with 0 errors"
```

If it did not start, run `zpool scrub tank`.

## 6. Clear the error counters

Once the cause is understood and the scrub is clean:

```sh
zpool clear tank
```

This resets the per-vdev read/write/checksum counters and clears the vdev-error
alert. It does not reset the scan result: a scan that reported errors keeps
the "scrub or resilver found errors" alert firing until the next clean scrub.

Keep serial numbers, SMART baselines and replacement history in private
maintenance records outside the checkout.
