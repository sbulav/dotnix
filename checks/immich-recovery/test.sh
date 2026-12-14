set -euo pipefail
export HOME=$TMPDIR RESTIC_REPOSITORY=$TMPDIR/repo RESTIC_PASSWORD=fixture
restic init
dir=$TMPDIR/backups
mkdir "$dir"
dump=$dir/immich-db-backup-20261214T020000-v3.4.2-pg16.16.sql.gz
touch "$dump.tmp" "$dir/uploaded-test.sql.gz" "$dir/.immich"
restic backup "$dir" --tag job=immich
if immich-select-dump latest "$dir" --tag job=immich; then exit 1; fi

# Generate a real pg_dump with the same extensions and cleanup flags as Immich.
export PGHOST="$TMPDIR" PGDATA="$TMPDIR/source" PGUSER=postgres PGDATABASE=immich
initdb -U postgres --no-locale -E UTF8
pg_ctl -l "$TMPDIR/server.log" -o "-h '' -k $PGHOST -c shared_preload_libraries=vchord.so" -w start
trap 'pg_ctl -m immediate stop' EXIT
createuser immich
createdb -O immich immich
psql -X -v ON_ERROR_STOP=1 <<'SQL'
CREATE EXTENSION vector;
CREATE EXTENSION vchord;
SET ROLE immich;
CREATE TABLE public."user" ("isAdmin" boolean);
CREATE TABLE public.asset (id int, embedding vector(3));
INSERT INTO public."user" VALUES (true);
INSERT INTO public.asset VALUES (1, '[1,2,3]');
SQL
pg_dump --clean --if-exists | gzip > "$dump"
pg_ctl -m fast -w stop
trap - EXIT
touch -d @1797200000 "$dump"
echo bad > "$dir/immich-db-backup-20261213T020000-v3.4.2-pg16.16.sql.gz"
restic backup "$dir" --tag job=immich
row=$(immich-select-dump latest "$dir" --tag job=immich)
IFS=$'\t' read -r snapshot epoch path <<<"$row"
[[ "$epoch" == 1797200000 && "$path" == "$dump" ]]
[[ "$(immich-select-dump "$snapshot" "$dir")" == "$row" ]]
restic dump "$snapshot" "$path" | immich-replay-dump
if head -c -5 "$dump" | immich-replay-dump; then exit 1; fi
if echo 'SELECT 1;' | gzip | immich-replay-dump; then exit 1; fi
touch "$out"
