# RESTIC_REPOSITORY and RESTIC_PASSWORD_FILE come from the monitor.
# Print snapshot ID, dump timestamp and path. Pin the ID before streaming data.
snapshot=$1 directory=$2
shift 2
listing=$(restic --no-cache ls --no-lock --json "$@" "$snapshot" "$directory")
# Only completed routine dumps. Ignore uploaded files, restore points and .tmp.
# Immich uses a sortable local timestamp in each routine filename.
row=$(jq -ers --arg dir "$directory" '
  (map(select(.id != null))[0].id) as $id |
  map(select(.type == "file" and .path == ($dir + "/" + .name)
      and (.name | test("^immich-db-backup-[0-9]{8}T[0-9]{6}-v[0-9A-Za-z.+_-]+-pg[0-9.]+\\.sql\\.gz$"))))
  | max_by(.name)
  | select(.size > 0 and ($id | test("^[0-9a-f]{64}$")))
  | [$id, .mtime, .path] | @tsv
' <<<"$listing")
IFS=$'\t' read -r id mtime path <<<"$row"
epoch=$(date -d "$mtime" +%s)
printf '%s\t%s\t%s\n' "$id" "$epoch" "$path"
