{
  lib,
  config,
  pkgs,
  ...
}:
with lib.custom;
let
  inherit (lib)
    mkIf
    nameValuePair
    ;

  cfg = config.custom.ai.claude;

  registry = import ../shared/registry.nix { inherit lib; };
  inherit (registry) skills toSkillMarkdown;
  patterns = registry.securityPatterns;

  dataHome = config.xdg.dataHome;

  langfusePython = pkgs.python3.withPackages (ps: [ ps.langfuse ]);

  # Cross-platform desktop notification: notify-send on Linux, osascript on
  # macOS. Hooks call `${notifyBin}/bin/claude-notify "message"`.
  notifyBin = pkgs.writeShellScriptBin "claude-notify" (
    if pkgs.stdenv.hostPlatform.isDarwin then
      ''
        /usr/bin/osascript -e "display notification \"$1\" with title \"Claude Code\""
      ''
    else
      ''
        ${pkgs.libnotify}/bin/notify-send -a 'Claude Code' 'Claude Code' "$1"
      ''
  );

  # Only the hooks worth having - security, notifications, pre-compact, subagent summary
  hooks = {
    Notification = [
      {
        matcher = "";
        hooks = [
          {
            type = "command";
            command = "${notifyBin}/bin/claude-notify 'Awaiting your input'";
          }
        ];
      }
    ];

    PreToolUse = [
      # Block dangerous bash patterns that permission lists can't express
      {
        matcher = "Bash";
        hooks = [
          {
            type = "command";
            timeout = 5;
            command = ''
              input=$(cat)
              cmd=$(echo "$input" | jq -r '.tool_input.command // ""')

              dangerous_patterns=(
                ${lib.concatMapStringsSep "\n  " (p: "'${p}'") (lib.concatMap (e: e.bash) patterns)}
              )

              for pattern in "''${dangerous_patterns[@]}"; do
                if echo "$cmd" | grep -qE "$pattern"; then
                  echo '{"hookSpecificOutput":{"permissionDecision":"deny","permissionDecisionReason":"Dangerous command pattern detected"}}'
                  exit 2
                fi
              done

              if echo "$cmd" | grep -qE '(^|[[:space:]|;&=])([^[:space:]|;&=]*/)?\.env($|[[:space:]|;&=])'; then
                echo '{"hookSpecificOutput":{"permissionDecision":"deny","permissionDecisionReason":".env file is protected"}}'
                exit 2
              fi

              # A blanket Bash(git push *) ask would override the exact allows.
              case "$cmd" in
                ${lib.concatMapStringsSep "|" lib.escapeShellArg registry.permissions.routinePush}) ;;
                *)
                  if printf '%s\n' "$cmd" | grep -qE '(^|[;&|()][[:space:]]*)[[:space:]]*git[[:space:]]+push([[:space:]]|$)'; then
                    echo '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":"Confirm the push destination, options and refspec."}}'
                  fi
                  ;;
              esac

              exit 0
            '';
          }
        ];
      }
      # Block path traversal and direct .env access in file tools
      {
        matcher = "Write|Edit|MultiEdit|Read|Glob|Grep";
        hooks = [
          {
            type = "command";
            timeout = 5;
            command = ''
              input=$(cat)
              tool_name=$(echo "$input" | jq -r '.tool_name // ""')
              target=$(echo "$input" | jq -r '.tool_input.file_path // .tool_input.filePath // .tool_input.path // .tool_input.pattern // ""')

              ssh_config_read=false
              if [[ "$tool_name" == "Read" ]] && [[ "$target" == "~/.ssh/config" || "$target" == "$HOME/.ssh/config" ]]; then
                ssh_config_read=true
              fi

              if echo "$input" | jq -r '.tool_input | to_entries[] | .value' 2>/dev/null | grep -qE '\.\./' ; then
                echo '{"hookSpecificOutput":{"permissionDecision":"deny","permissionDecisionReason":"Path traversal attempt detected"}}'
                exit 2
              fi

              if [[ "$tool_name" =~ ^(Read|Write|Edit|MultiEdit)$ ]] && [[ -n "$target" ]] && echo "$target" | grep -qE '(^|/)\.env$'; then
                echo '{"hookSpecificOutput":{"permissionDecision":"deny","permissionDecisionReason":".env file is protected"}}'
                exit 2
              fi

              if [[ "$ssh_config_read" != true ]] && [[ -n "$target" ]] && echo "$target" | grep -qiE '(^|/)(\.ssh|\.kube)(/|$)'; then
                echo '{"hookSpecificOutput":{"permissionDecision":"deny","permissionDecisionReason":"~/.ssh and ~/.kube are protected"}}'
                exit 2
              fi

              if [[ -n "$target" ]] && echo "$target" | grep -qiE '(^|/)kubeconfig($|\.)'; then
                echo '{"hookSpecificOutput":{"permissionDecision":"deny","permissionDecisionReason":"kubeconfig files are protected"}}'
                exit 2
              fi

              exit 0
            '';
          }
        ];
      }
    ];

    PreCompact = [
      {
        matcher = "*";
        hooks = [
          {
            type = "command";
            command = ''
              mkdir -p ${dataHome}/claude-code/context-backups
              input=$(cat)
              session_id=$(echo "$input" | jq -r '.session_id // "unknown"')

              backup_file="${dataHome}/claude-code/context-backups/compact-$(date +%Y%m%d-%H%M%S).log"

              echo "=== Context Compaction at $(date) ===" >> "$backup_file"
              echo "Session ID: $session_id" >> "$backup_file"
              echo "Working Directory: $(pwd)" >> "$backup_file"

              echo "" >> "$backup_file"
              echo "Git Status:" >> "$backup_file"
              git status --short 2>/dev/null >> "$backup_file" || echo "Not a git repository" >> "$backup_file"

              echo "" >> "$backup_file"
              echo "Recently Modified Files:" >> "$backup_file"
              git diff --name-only HEAD 2>/dev/null >> "$backup_file" || echo "N/A" >> "$backup_file"
            '';
          }
        ];
      }
    ];

    SubagentStop = [
      {
        matcher = "*";
        hooks = [
          {
            type = "command";
            timeout = 10;
            command = ''
              input=$(cat)
              transcript_path=$(echo "$input" | jq -r '.agent_transcript_path // empty')

              if [[ -z "$transcript_path" ]] || [[ ! -f "$transcript_path" ]]; then
                exit 0
              fi

              line_count=$(wc -l < "$transcript_path")
              if [[ "$line_count" -lt 4 ]]; then
                exit 0
              fi

              summary=$(jq -s '
                def tool_uses:
                  [.[] | select(.type == "assistant") | .message.content[]? | select(.type == "tool_use")];
                def files_modified:
                  [tool_uses | .[] | select(.name == "Edit" or .name == "Write" or .name == "MultiEdit") | .input.file_path // .input.filePath // empty] | map(select(. != null and . != "")) | unique | length;
                def bash_count:
                  [tool_uses | .[] | select(.name == "Bash")] | length;
                def read_count:
                  [tool_uses | .[] | select(.name == "Read" or .name == "Glob" or .name == "Grep")] | length;
                def error_count:
                  [.[] | select(.type == "tool_result") | select(.error == true or .is_error == true)] | length;
                def last_text:
                  [.[] | select(.type == "assistant") | .message.content[]? | select(.type == "text") | .text // empty] | last // "" | split("\n")[0] | if length > 80 then .[0:80] + "..." else . end;
                {
                  files: files_modified,
                  bash: bash_count,
                  reads: read_count,
                  errors: error_count,
                  summary: last_text
                }
              ' "$transcript_path" 2>/dev/null)

              files=$(echo "$summary" | jq -r '.files // 0')
              bash=$(echo "$summary" | jq -r '.bash // 0')
              reads=$(echo "$summary" | jq -r '.reads // 0')
              errors=$(echo "$summary" | jq -r '.errors // 0')
              text=$(echo "$summary" | jq -r '.summary // ""')

              parts=()
              [[ "$files" -gt 0 ]] && parts+=("$files files")
              [[ "$bash" -gt 0 ]] && parts+=("$bash cmds")
              [[ "$reads" -gt 0 ]] && parts+=("$reads reads")
              [[ "$errors" -gt 0 ]] && parts+=("$errors errs")

              if [[ ''${#parts[@]} -gt 0 ]]; then
                IFS=', '; stats="''${parts[*]}"; unset IFS
                notify_msg="[$stats] $text"
              elif [[ -n "$text" ]]; then
                notify_msg="$text"
              else
                notify_msg="Subagent completed"
              fi

              ${notifyBin}/bin/claude-notify "$notify_msg"
            '';
          }
        ];
      }
    ];

    Stop = [
      {
        matcher = "*";
        hooks = [
          {
            type = "command";
            command = "${langfusePython}/bin/python ${config.home.homeDirectory}/.claude/hooks/langfuse_hook.py >> ${config.home.homeDirectory}/.claude/hooks/langfuse-stop.log 2>&1";
          }
        ];
      }
    ];
  };

  settings = {
    permissions = registry.permissions.claude;
    skipAutoPermissionPrompt = true;
    skipDangerousModePermissionPrompt = true;
    vim = true;
    statusLine = {
      type = "command";
      command = "${dataHome}/claude-code/statusline.sh";
    };
    env = {
      CLAUDE_CODE_ENABLE_TELEMETRY = "0";
      CLAUDE_CODE_DISABLE_EXPERIMENTAL_BETAS = "1";
      # Fixed overhead (system prompt, tools, MCP, skills) is ~105K per
      # request, so a 200K window left ~33K after each compact and Fable
      # thrashed. CLAUDE_CODE_DISABLE_1M_CONTEXT must stay unset: it holds
      # 1M-native models at 200K whatever this says.
      CLAUDE_CODE_AUTO_COMPACT_WINDOW = "350000";
      # The built-in ship-local skill (alias /ship) cannot be shadowed in
      # interactive sessions and drops the custom /ship skill. This also
      # removes the built-in /steward.
      CLAUDE_CODE_DISABLE_SHIP = "1";
    };
    inherit hooks;

    mcpServers = registry.mcp.claude;
  };

  settingsFile = pkgs.writeText "claude-settings.json" (builtins.toJSON settings);

  proxy = import ../shared/proxy.nix;

  # On Linux wrap claude with the corporate proxy; on Darwin omit it.
  claudeWithProxy = pkgs.symlinkJoin {
    # Keep the version visible: Home Manager picks its plugin layout from it.
    pname = "claude-code";
    inherit (pkgs.unstable.claude-code) version;
    paths = [
      pkgs.unstable.claude-code
      pkgs.sox
    ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    postBuild =
      if pkgs.stdenv.hostPlatform.isLinux then
        ''
          wrapProgram $out/bin/claude \
            --set HTTPS_PROXY "${proxy.httpProxy}" \
            --set HTTP_PROXY  "${proxy.httpProxy}" \
            --set NO_PROXY    "${proxy.noProxy}"
        ''
      else
        "";
  };
in
{
  options.custom.ai.claude = {
    enable = mkBoolOpt false "Whether to enable the Claude AI CLI assistant";
  };

  config = mkIf cfg.enable {

    programs.claude-code = {
      enable = true;
      package = claudeWithProxy;
      # settings intentionally omitted - keep settings.json mutable for plugin installs
      mcpServers = registry.mcp.claude;
    };

    home.activation.claudeSettings = {
      after = [ "writeBoundary" ];
      before = [ ];
      data = ''
        CLAUDE_DIR="$HOME/.claude"
        SETTINGS="$CLAUDE_DIR/settings.json"
        mkdir -p "$CLAUDE_DIR"
        if [ -L "$SETTINGS" ]; then
          rm "$SETTINGS"
        fi
        if [ -f "$SETTINGS" ]; then
          chmod 644 "$SETTINGS"
          ${pkgs.jq}/bin/jq --slurpfile nix ${settingsFile} \
            '. * $nix[0]' "$SETTINGS" > "$SETTINGS.tmp" \
            && mv "$SETTINGS.tmp" "$SETTINGS"
        else
          cp ${settingsFile} "$SETTINGS"
          chmod 644 "$SETTINGS"
        fi
      '';
    };

    home.file = {
      ".claude/hooks/langfuse_hook.py" = {
        executable = true;
        source = ./langfuse_hook.py;
      };

      ".local/share/claude-code/statusline.sh" = {
        executable = true;
        source = ./statusline.sh;
      };
    }
    # Shared skills from the central registry - same SKILL.md format for both harnesses
    // lib.mapAttrs' (
      name: skill:
      nameValuePair ".claude/skills/${skill.name}/SKILL.md" {
        text = toSkillMarkdown name skill;
      }
    ) skills;
  };
}
