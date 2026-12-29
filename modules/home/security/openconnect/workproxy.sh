listen=127.0.0.1:1080
proxy="socks5h://$listen"
socket="$HOME/.cache/workproxy/ssh.sock"

running() {
  ssh -S "$socket" -O check "$gateway" >/dev/null 2>&1
}

usage() {
  echo "Usage: workproxy up | down | status | run COMMAND [ARG ...]" >&2
  exit 2
}

[[ $# == 1 || ${1:-} == run ]] || usage

case "${1:-}" in
  up)
    if ! running; then
      umask 077
      mkdir -p "${socket%/*}"
      ssh -fN -S "$socket" -D "$listen" \
        -o ControlMaster=auto -o ControlPersist=no \
        -o ExitOnForwardFailure=yes -o ConnectTimeout=10 \
        -o ServerAliveInterval=15 -o ServerAliveCountMax=3 "$gateway"
    fi
    echo "workproxy is up: $proxy via $gateway"
    ;;
  status)
    if ! running; then
      echo "workproxy is down"
      exit 1
    fi
    echo "workproxy is up: $proxy via $gateway"
    ;;
  down)
    if running; then
      ssh -S "$socket" -O exit "$gateway"
    fi
    echo "workproxy is down"
    ;;
  run)
    shift
    [[ $# -gt 0 ]] || usage
    if ! running; then
      echo "workproxy is down; start it with 'workproxy up'" >&2
      exit 1
    fi
    # socks5h resolves hostnames on the gateway using the VPN's split DNS.
    unset NO_PROXY no_proxy
    export ALL_PROXY="$proxy" HTTP_PROXY="$proxy" HTTPS_PROXY="$proxy"
    export all_proxy="$proxy" http_proxy="$proxy" https_proxy="$proxy"
    exec -- "$@"
    ;;
  *) usage ;;
esac
