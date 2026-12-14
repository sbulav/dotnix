# Runs as a disposable user. The only input is the gzip stream on stdin.
umask 077
work=$(mktemp -d)
export PGHOST="$work" PGDATA="$work/db" PGUSER=postgres PGDATABASE=immich
cleanup() {
  if [[ -f "$PGDATA/postmaster.pid" ]]; then
    pg_ctl -m immediate -w stop >/dev/null || return 1
  fi
  rm -rf "$work"
}
trap cleanup EXIT
trap 'exit 143' TERM INT
initdb -U postgres --no-locale -E UTF8 --auth-local=trust --auth-host=reject >/dev/null
cat >>"$PGDATA/postgresql.conf" <<CONF
listen_addresses = ''
unix_socket_directories = '$PGHOST'
shared_preload_libraries = 'vchord.so'
CONF
pg_ctl -l "$work/server.log" -w start >/dev/null
createuser immich
createdb -O immich immich
# pipefail catches truncated gzip input even when the SQL happened to parse.
# Never put SQL, row values or names from the database into the journal.
if ! gzip -dc | psql -X -q -1 -v ON_ERROR_STOP=1 -f - > /dev/null 2>"$work/restore.log"; then
  echo "Immich gzip validation or SQL import failed" >&2
  exit 1
fi
valid=$(psql -XAt -v ON_ERROR_STOP=1 -c '
  SELECT EXISTS (SELECT FROM public."user" WHERE "isAdmin")
     AND EXISTS (SELECT FROM public.asset);')
[[ "$valid" == t ]] || { echo "Missing Immich administrator or assets" >&2; exit 1; }
