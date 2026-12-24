{
  lib,
  config,
  pkgs,
  ...
}:
let
  inherit (lib)
    mkEnableOption
    mkIf
    mkMerge
    mkOption
    types
    nameValuePair
    filterAttrs
    ;

  cfg = config.custom.ai.opencode;

  # Constants for paths and settings
  agentDir = ./agent;
  commandDir = ./command;
  pluginDir = ./plugin;
  utilsDir = ./utils;
  providersPath = ./providers.nix;
  configSchema = "https://opencode.ai/config.json";

  proxy = import ../shared/proxy.nix;
  registry = import ../shared/registry.nix { inherit lib; };

  # Provider configs reference API keys as {env:NAME}, resolved in the env of
  # the shared `opencode serve` daemon. The keys are exported only by login
  # fish shells, so a daemon spawned by systemd --user or a desktop launcher
  # starts with them empty and every gateway answers 401 "Invalid token in
  # header". Fill each referenced key that is unset/empty from the same
  # sops-rendered file fish reads — only those keys, never the whole file (it
  # also holds VPN passwords). Caller env wins; a missing file is a no-op.
  credentialsFile = "${config.home.homeDirectory}/.ssh/sops-env-credentials";
  envKeyNames = lib.unique (
    map builtins.head (
      lib.filter builtins.isList (
        builtins.split "[{]env:([A-Za-z_][A-Za-z0-9_]*)[}]" (builtins.toJSON finalSettings)
      )
    )
  );
  readEnvKey = name: ''
    ${pkgs.gnused}/bin/sed -n 's/^${name}=//p' "$__oc_creds" | ${pkgs.coreutils}/bin/tail -n 1
  '';
  fillEnvKey = name: ''
    if [ -z "''${${name}:-}" ]; then
      __oc_val=$(${readEnvKey name})
      if [ -n "$__oc_val" ]; then
        export ${name}="$__oc_val"
      fi
    fi
  '';
  loadEnvKeys = ''
    __oc_creds=${lib.escapeShellArg credentialsFile}
    __oc_val=
    __oc_hhdev_key=
    if [ -r "$__oc_creds" ]; then
      __oc_hhdev_key=$(${readEnvKey "OPENAI_API_KEY"})
    ${lib.concatMapStrings fillEnvKey envKeyNames}fi

    # The credentials file historically stores the HHDev token as OPENAI_API_KEY.
    # Move that token out of the public provider's environment while preserving
    # a separate OpenAI API key supplied by the caller.
    if [ -z "''${HHDEV_API_KEY:-}" ] && [ -n "$__oc_hhdev_key" ]; then
      export HHDEV_API_KEY="$__oc_hhdev_key"
    fi
    if [ -n "''${OPENAI_API_KEY:-}" ] &&
      { [ "$OPENAI_API_KEY" = "$__oc_hhdev_key" ] || [ "$OPENAI_API_KEY" = "''${HHDEV_API_KEY:-}" ]; }; then
      unset OPENAI_API_KEY
    fi
    unset __oc_creds __oc_val __oc_hhdev_key
  '';

  wrapperFlags =
    # Route OpenAI API traffic through fwdproxy and let internal gateways
    # match NO_PROXY. Override inherited proxy variables so `opencode run`
    # workers use the same routing as interactive sessions.
    [
      "--set HTTPS_PROXY '${proxy.httpProxy}'"
      "--set HTTP_PROXY '${proxy.httpProxy}'"
      "--set NO_PROXY '${proxy.noProxy}'"
    ]
    ++ lib.optionals (envKeyNames != [ ]) [
      "--run ${lib.escapeShellArg loadEnvKeys}"
    ];

  opencodeWrapped = pkgs.symlinkJoin {
    name = "opencode";
    paths = [ pkgs.unstable.opencode ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    postBuild = ''
      wrapProgram $out/bin/opencode ${lib.concatStringsSep " " wrapperFlags}
    '';
  };

  # Shell used by the bash tool (and TUI terminal). The proxy env above is for
  # the opencode process's API traffic only — shell commands (kubectl, nix,
  # fj, git) must run direct, so strip the vars before handing over to the
  # user's shell. A command can still opt back in with an inline
  # `HTTPS_PROXY=... cmd` since the unset happens at shell startup.
  proxyFreeShell = pkgs.writeShellScript "opencode-shell" ''
    unset HTTP_PROXY HTTPS_PROXY http_proxy https_proxy ALL_PROXY all_proxy NO_PROXY no_proxy
    exec "''${SHELL:-${pkgs.bash}/bin/bash}" "$@"
  '';

  # Import separate configuration files
  providers = import providersPath;

  # Helper function to process config directories
  # dirPath: path to directory containing .nix files
  # Returns: attrset of name -> config for all valid .nix files
  processConfigDir =
    dirPath:
    let
      files = builtins.readDir dirPath;
      nixFiles = filterAttrs (name: _: lib.hasSuffix ".nix" name) files;
    in
    lib.mapAttrs' (
      name: _:
      let
        filePath = dirPath + "/${name}";
      in
      if builtins.pathExists filePath then
        let
          fileName = lib.removeSuffix ".nix" name;
          config = import filePath;
        in
        nameValuePair fileName config
      else
        # Skip missing files without error
        null
    ) nixFiles;

  # Import configurations from directories
  agents = processConfigDir agentDir;
  commands = processConfigDir commandDir;
  inherit (registry) skills;
  plugins = processConfigDir pluginDir;

  # An agent with `prompt_secret = "<sops key>"` gets that secret appended to
  # its prompt. Its file is then rendered as a sops template, so the secret
  # part never reaches git or the store. Without sops only the public part
  # of the prompt is rendered.
  sopsEnabled = config.custom.security.sops.enable;
  secretAgents = filterAttrs (_: a: sopsEnabled && a ? prompt_secret) agents;
  plainAgents = filterAttrs (name: _: !(secretAgents ? ${name})) agents;

  # Process physical utility scripts from utils directory
  physicalUtils =
    if builtins.pathExists utilsDir then
      let
        files = builtins.readDir utilsDir;
      in
      lib.mapAttrs' (
        name: _:
        let
          filePath = utilsDir + "/${name}";
        in
        if builtins.pathExists filePath then
          let
            content = builtins.readFile filePath;
          in
          nameValuePair name content
        else
          null
      ) files
    else
      { };

  # Helper functions to convert Nix to YAML/Markdown

  # Convert optional value to YAML field, skipping null/empty
  # key: string, value: any -> string
  optionalYamlField =
    key: value: if value != null && value != "" then "${key}: ${builtins.toJSON value}" else "";

  # Convert tools attrset to YAML format
  # tools: attrset of name -> enabled -> string
  # Only disabled tools are emitted. opencode reads `<tool>: true` as an
  # "allow everything" permission rule placed after the global ones, so it
  # would cancel the global bash ask/deny rules and the ask on `.env` reads.
  toolsToYaml =
    tools:
    let
      disabled = lib.filterAttrs (_: enabled: !enabled) tools;
      toolLines = lib.mapAttrsToList (name: _: "  ${name}: false") disabled;
    in
    if disabled == { } then "" else "tools:\n" + lib.concatStringsSep "\n" toolLines;

  # Convert permissions attrset to YAML format
  # permission: attrset of name -> value or subattrset -> string
  permissionToYaml =
    permission:
    if permission == { } then
      ""
    else
      let
        permLines = lib.mapAttrsToList (
          name: value:
          if builtins.isAttrs value then
            let
              subLines = lib.mapAttrsToList (subName: subValue: "      \"${subName}\": \"${subValue}\"") value;
            in
            "  ${name}:\n" + lib.concatStringsSep "\n" subLines
          else
            "  ${name}: \"${value}\""
        ) permission;
      in
      "permission:\n" + lib.concatStringsSep "\n" permLines;

  # Generate common YAML header for markdown
  # config: attrset with description and optional fields -> string
  yamlHeader = config: ''
    ---
    description: ${builtins.toJSON config.description}
  '';

  # Generate agent markdown file
  # name: string, config: attrset -> string
  toMarkdownAgent = _name: config: ''
    ${yamlHeader config}
    ${optionalYamlField "mode" (config.mode or null)}
    ${optionalYamlField "model" (config.model or null)}
    ${optionalYamlField "temperature" (config.temperature or null)}
    ${toolsToYaml (config.tools or { })}
    ${permissionToYaml (config.permission or { })}
    ---
    ${config.system_prompt or ""}
  '';

  # Generate command markdown file
  # name: string, config: attrset -> string
  toMarkdownCommand = _name: config: ''
    ${yamlHeader config}
    ${optionalYamlField "agent" (config.agent or null)}
    ${optionalYamlField "model" (config.model or null)}
    ---
    ${config.requirements or config.context or ""}
    ${config.task or ""}
  '';

  # Default configuration settings
  defaultSettings = {
    model = "hhdev-glm5-fp8/zai-org/GLM-5.3-Flash";
    # Titles and summaries are pure text work: hand them to the fastest free
    # self-hosted model instead of occupying GLM.
    small_model = "hhdev-gemma4-26b/google/gemma-4-26B-A4B-it";

    permissions = registry.permissions.opencode;

    disabled_providers = [
      # "openai"
      "amazon-bedrock"
      # "opencode"
    ];

    inherit providers;
    mcp = registry.mcp.opencode;

    username = "s.bulavintsev";

    "$schema" = configSchema;
    shell = "${proxyFreeShell}";
  };

  # Final settings with user overrides
  finalSettings = lib.recursiveUpdate defaultSettings cfg.settings;
in
{
  options.custom.ai.opencode = {
    enable = mkEnableOption "Enable opencode AI assistant";

    settings = mkOption {
      type = types.attrs;
      default = { };
      description = "Configuration for opencode.json";
    };

    utils = mkOption {
      type = types.attrsOf types.lines;
      default = { };
      description = "Utility scripts placed in the utils directory";
    };

    plugins = mkOption {
      type = types.attrsOf types.lines;
      default = { };
      description = "Plugin JS files to generate (merged with plugin/ directory)";
    };
  };

  config = mkIf cfg.enable (mkMerge [
    {
      home.packages = [
        opencodeWrapped
      ];

      xdg.configFile = {
        "opencode/opencode.json".text = builtins.toJSON finalSettings;
      }
      # Agent markdown files
      // lib.mapAttrs' (
        name: value:
        nameValuePair "opencode/agents/${name}.md" {
          text = toMarkdownAgent name value;
        }
      ) plainAgents
      # Command markdown files
      // lib.mapAttrs' (
        name: value:
        nameValuePair "opencode/commands/${name}.md" {
          text = toMarkdownCommand name value;
        }
      ) commands
      # Skill markdown files (placed in skills/<name>/SKILL.md)
      // lib.mapAttrs' (
        name: value:
        nameValuePair "opencode/skills/${value.name}/SKILL.md" {
          text = registry.toSkillMarkdown name value;
        }
      ) skills
      # Utility scripts (from both options and physical files)
      // lib.mapAttrs' (
        name: value:
        nameValuePair "opencode/utils/${name}" {
          text = value;
          executable = true;
        }
      ) (cfg.utils // physicalUtils)
      # Plugin JS files (from both options and physical files)
      // lib.mapAttrs' (
        name: value:
        nameValuePair "opencode/plugins/${name}.js" {
          text = value;
        }
      ) (cfg.plugins // plugins);
    }
    (mkIf (secretAgents != { }) {
      custom.security.sops.secrets = lib.mapAttrs' (
        _: agent: nameValuePair agent.prompt_secret { }
      ) secretAgents;

      sops.templates = lib.mapAttrs' (
        name: agent:
        nameValuePair "opencode-agent-${name}.md" {
          content = toMarkdownAgent name (
            agent
            // {
              system_prompt = (agent.system_prompt or "") + config.sops.placeholder.${agent.prompt_secret};
            }
          );
          path = "${config.xdg.configHome}/opencode/agents/${name}.md";
        }
      ) secretAgents;
    })
  ]);
}
