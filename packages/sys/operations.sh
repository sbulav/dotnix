# ssh joins remote arguments into a shell command. Only send fixed verbs,
# known hosts and validated unit names. Never interpolate a flake reference.
server_host() {
  case "$1" in
    beez|zanoza) ;;
    *) fail "expected beez or zanoza, got $1" ;;
  esac
}

server_read() {
  local host=$1
  shift
  server_host "$host"
  ssh -T -o ConnectTimeout=5 -o ServerAliveInterval=10 -o ServerAliveCountMax=2 \
    "$host" bash -s -- "$1" "$host" "${@:2}" < "$SERVER_SCRIPT"
}

cmd_status() {
  require_at_most 1 "$@"
  if (( $# )); then
    server_read "$1" status
  else
    local host rc=0
    for host in zanoza beez; do
      if ! server_read "$host" status; then
        printf 'sys: %s needs attention or could not be reached\n' "$host" >&2
        rc=1
      fi
    done
    return "$rc"
  fi
}

cmd_logs() {
  local follow=once
  if [[ ${1:-} == -f ]]; then follow=follow; shift; fi
  require_at_most 2 "$@"
  [[ ${1:-} =~ ^[a-zA-Z0-9_][a-zA-Z0-9_.@-]*$ ]] || fail "expected a service or container name"
  server_read "${2:-zanoza}" logs "$1" "$follow"
}

cmd_diff() (
  require_at_most 2 "$@"
  server_host "${1:-}"
  local flake work target rc=0
  flake=$(resolve_flake "${2:-}")
  work=$(mktemp -d)
  trap 'rm -rf "$work"' EXIT
  server_read "$1" closure >"$work/current"
  [[ -s "$work/current" ]] || fail "empty running closure for $1"
  target=$(nix build --no-link --no-write-lock-file --print-out-paths \
    "$flake#nixosConfigurations.$1.config.system.build.toplevel")
  nix path-info -r "$target" >"$work/candidate"
  # The running closure may only exist on the server. Compare names and
  # versions without copying a whole old system back to the workstation.
  for side in current candidate; do
    sed -E 's|^/nix/store/[a-z0-9]{32}-||' "$work/$side" | LC_ALL=C sort >"$work/$side.names"
  done
  diff -U0 -L "$1 running" -L "$1 candidate" "$work/current.names" "$work/candidate.names" || rc=$?
  case "$rc" in
    0) printf 'No closure name or version changes (store hashes ignored).\n' ;;
    1) return 0 ;;
    *) return "$rc" ;;
  esac
)
