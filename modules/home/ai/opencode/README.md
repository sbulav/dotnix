# OpenCode Custom Home Manager Module

This module provides a modular configuration for the OpenCode AI assistant under the `custom.ai.opencode` namespace, organized into separate files for better maintainability.

## Structure

- `default.nix` - Main module definition using `programs.opencode`
- `providers.nix` - AI provider configurations (OpenAI, Anthropic, etc.)
- `mcp-servers.nix` - MCP (Model Context Protocol) server configurations
- `agent/` - Source directory for agent configuration files (`.nix` files)
- `command/` - Source directory for command configuration files (`.nix` files)
- `skill/` - Directory for skill configuration files (`.nix` files)

## Usage

Enable the module in your Home Manager configuration:

```nix
{
  custom.ai.opencode = {
    enable = true;
    settings = {
      # Override default settings here
      model = "hhdev-glm5-fp8/zai-org/GLM-5.3-Flash";
      theme = "dark";
    };
  };
}
```

## Adding Custom Providers

Edit `providers.nix` to add new AI providers:

```nix
{
  "my-custom-provider" = {
    name = "My Custom Provider";
    package = "@opencode/ai/providers/openai-compatible";
    settings = {
      baseURL = "https://my-api.example.com";
      apiKey = "{env:CUSTOM_API_KEY}";
    };
    models = {
      "my-model" = {
        name = "My Model";
      };
    };
  };
}
```

Provider entries use OpenCode V2 syntax under `settings.providers`. For a
gateway serving known models, set `canonical = "openai"` (or `anthropic`,
`google`, `xai`, `deepseek`) to inherit the upstream catalog metadata.
Self-hosted entries need explicit deployment limits and capabilities.

## Adding Agents

Create `.nix` files in the `agent/` directory:

```nix
# agent/coding-assistant.nix
{
  name = "Coding Assistant";
  description = "Specialized coding assistant";
  model = "hhdev-glm5-fp8/zai-org/GLM-5.3-Flash";
  temperature = 0.3;
  system_prompt = "You are a helpful coding assistant...";
}
```

An agent can keep part of its prompt out of git: set
`prompt_secret = "<sops key>"` and store that text under the key in
`secrets/<user>/default.yaml`. The module then renders the agent file as a
sops template with the secret appended to `system_prompt`. On a home without
sops only the public part is rendered.

### Included Agents

- **jira**: Primary agent (mode) for Jira analysis and issue creation through the `jira`, `wiki`, `sourcebot`, `release-radar` and `onyx` MCP servers. Read-only by default. Its site profile lives in sops under `opencode_jira_site_profile`.
- **committer**: Generate and apply Conventional Commits for staged changes, safely. Uses the module default model with low temperature for deterministic formatting. Has restricted permissions to prevent accidental file modifications.
- **pr-creator**: Creates Pull Requests in Forgejo from the current branch. Determines owner/repo and default branch from git, generates a concise Russian description based on commits, and calls curl with FJ_TOKEN. Uses restricted permissions for safe git operations and API calls.

### Included Commands

- **commit**: Draft (and optionally apply) a Conventional Commit for staged changes. Uses the `committer` agent to analyze staged changes and propose a properly formatted Conventional Commit message. Requires user confirmation before applying the commit.
- **pr**: Create a Pull Request in Forgejo from the current branch with a concise Russian description. Uses the `pr-creator` agent to determine repository details from git, generate PR content, and call the Forgejo API. Supports argument overrides for title, body, base branch, host, owner, and repo. Includes dry-run mode for testing.

## Adding Commands

Create `.nix` files in the `command/` directory:

```nix
# command/format-code.nix
{
  name = "Format Code";
  description = "Format the current file";
  command = "prettier --write $FILE";
  timeout = 10;
}
```

## Adding Skills

Create `.nix` files in the `skill/` directory to define reusable agent behaviors:

```nix
# skill/my-skill.nix
{
  name = "my-skill";
  version = "1.0.0";
  description = "Brief description of what this skill does";
  allowed-tools = [ "Read" "Write" "Edit" ];
  content = ''
    # Skill Instructions

    Detailed instructions for the agent on how to use this skill.
    This content appears after the YAML frontmatter in the generated SKILL.md.
  '';
}
```

Skill files are automatically converted to `SKILL.md` format with proper YAML frontmatter and placed in `~/.config/opencode/skills/<name>/SKILL.md`.

### Included Skills

- **humanizer**: Removes signs of AI-generated writing from prose — essays, posts, messages, commit and PR descriptions. Based on Wikipedia's "Signs of AI writing" guide. Technical documentation goes to technical-writer instead.
- **technical-writer**: Writes, improves and reviews technical documentation in English or Russian — runbooks, READMEs, how-tos, reference, architecture docs, ADRs, postmortems, wiki pages. Works sources-first: every command, number and link in the result is traced to a config, manifest or command output, or listed for the author.

## MCP Servers

MCP servers come from the shared catalog `modules/home/ai/shared/mcp-servers.nix`;
`providers` decides which harness gets each one:

```nix
{
  my-server = {
    providers = [ "opencode" ];
    remote = {
      url = "https://example.com/mcp";
      headers.Authorization = "Bearer {env:MY_MCP_TOKEN}";
    };
  };
}
```

Authenticated remotes use `remote.headers` with `{env:NAME}` references
(opencode only). The token must exist as `NAME=value` in the sops env
credentials file; the opencode wrapper exports each referenced key from it.

## Generated Files

The module generates the following configuration files in `~/.config/opencode/`:

- `opencode.json` - Main configuration
- `agents/*.md` - Agent markdown configurations
- `commands/*.md` - Command markdown configurations
- `skills/<name>/SKILL.md` - Skill definitions (loaded on-demand via the skill tool)
- `utils/*` - Utility scripts (if configured)
