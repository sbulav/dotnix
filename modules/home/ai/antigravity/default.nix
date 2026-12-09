{
  config,
  lib,
  pkgs,
  ...
}:
with lib;
with lib.custom;
let
  cfg = config.custom.ai.antigravity;
  proxy = import ../shared/proxy.nix;

  # The agy binary is a vendor install outside the store (nix-ld supplies its
  # loader on Linux). This wrapper shadows it on PATH wherever the HM profile
  # precedes the vendor directory, pinning the proxy topology like the claude
  # and opencode wrappers. The account is only eligible through fwdproxy, on
  # every platform. agy self-updates on startup whenever its directory is
  # writable and swaps the binary in place; the env switch only accepts
  # `true` (`1` is ignored).
  agy = pkgs.writeShellScriptBin "agy" ''
    export HTTPS_PROXY='${proxy.httpProxy}' HTTP_PROXY='${proxy.httpProxy}'
    export NO_PROXY='${proxy.noProxy}'
    export AGY_CLI_DISABLE_AUTO_UPDATE=true
    exec '${cfg.binary}' "$@"
  '';

  # Headless one-shot entry point for scripts and reviewing agents. It calls
  # the wrapper by store path, so a vendor agy earlier on PATH cannot bypass
  # the proxy.
  agy-run = pkgs.writeShellApplication {
    name = "agy-run";
    runtimeInputs = [ pkgs.jq ];
    text = ''
        usage() {
          cat <<'EOF'
      agy-run — non-interactive Antigravity CLI (Gemini) for scripts and agents.

      Usage:
        agy-run [options] "prompt"     one-shot; answer on stdout
        agy-run [options] -            read the prompt from stdin

      Options:
        -m, --model <id>          bare model ID, e.g. gemini-4-hydrogen-high
                                  (list with `agy models`); default: agy settings
        -e, --effort <level>      low|medium|high|xhigh|max
        -c, --conversation <id>   continue a specific conversation
        -d, --add-dir <dir>       add a workspace directory (repeatable)
        -t, --timeout <dur>       print timeout (default 900s; 0 = none)
        -j, --json                print agy's raw JSON result instead of the text

      The conversation id goes to stderr as `conversation: <uuid>`; stdout
      carries only the answer. Exits non-zero when the status is not SUCCESS,
      the response is empty, or agy denied an action (headless agy auto-denies
      shell commands, so tell it to answer by reading only).
      EOF
        }

        need_val() {
          if [ "$2" -lt 2 ]; then
            echo "agy-run: $1 requires a value" >&2
            exit 2
          fi
        }

        args=()
        timeout=900s
        json=0
        while [ $# -gt 0 ]; do
          case "$1" in
            -c|--conversation) need_val "$1" $#; args+=(--conversation "$2"); shift 2 ;;
            -m|--model)        need_val "$1" $#; args+=(--model "$2"); shift 2 ;;
            -e|--effort)       need_val "$1" $#; args+=(--effort "$2"); shift 2 ;;
            -d|--add-dir)      need_val "$1" $#; args+=(--add-dir "$2"); shift 2 ;;
            -t|--timeout)      need_val "$1" $#; timeout="$2"; shift 2 ;;
            -j|--json)         json=1; shift ;;
            -h|--help)         usage; exit 0 ;;
            --)                shift; break ;;
            -)                 break ;;
            -*)                echo "agy-run: unknown option $1" >&2; exit 2 ;;
            *)                 break ;;
          esac
        done

        if [ $# -eq 0 ]; then
          echo "agy-run: no prompt given (see agy-run --help)." >&2
          exit 2
        fi
        if [ "$*" = "-" ]; then
          prompt=$(cat)
        else
          prompt="$*"
        fi
        if [ -z "$prompt" ]; then
          echo "agy-run: empty prompt." >&2
          exit 2
        fi

        # --print takes the prompt as its value, so it goes last.
        rc=0
        out=$('${agy}/bin/agy' "''${args[@]}" --output-format json \
          --print-timeout "$timeout" --print "$prompt") || rc=$?

        if ! jq -e 'type == "object"' >/dev/null 2>&1 <<<"$out"; then
          printf '%s\n' "$out" >&2
          echo "agy-run: agy exited $rc without a JSON result" >&2
          exit $(( rc ? rc : 1 ))
        fi

        id=$(jq -r '.conversation_id // empty' <<<"$out")
        [ -n "$id" ] && echo "conversation: $id" >&2

        if [ "$json" -eq 1 ]; then
          printf '%s\n' "$out"
        else
          jq -r '.response // empty' <<<"$out"
        fi

        if ! jq -e '.status == "SUCCESS" and ((.response // "") | length > 0)
                    and ((.denied_actions // []) | length == 0)' >/dev/null <<<"$out"; then
          jq -c '{status, error, denied_actions} | with_entries(select(.value != null))' \
            <<<"$out" >&2
          exit $(( rc ? rc : 1 ))
        fi
        exit "$rc"
    '';
  };
in
{
  options.custom.ai.antigravity = {
    enable = mkBoolOpt false "Whether to wrap the vendor-installed Antigravity CLI (agy) with the corporate proxy";
    binary = mkOpt types.str "/usr/local/bin/agy" "Path to the vendor-installed agy binary";
  };

  config = mkIf cfg.enable {
    home.packages = [
      agy
      agy-run
    ];
  };
}
