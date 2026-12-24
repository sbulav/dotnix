# Central MCP server catalog — the single source both harness modules render
# from (via registry.nix). `providers` controls who gets a server; the split
# below deliberately preserves the historical per-harness sets. Local servers
# carry { command, args }; remote ones carry { remote.url }. `enabled` only
# matters to opencode (claude has no per-server toggle). Remote servers may
# also carry `remote.headers` (opencode only): values use opencode's
# `{env:NAME}` substitution, which the opencode wrapper fills from the
# sops-rendered env credentials file. Tokens go into sops, never into this file.
{
  kubernetes = {
    providers = [
      "claude"
      "opencode"
    ];
    local = {
      command = "mcp-k8s-go";
      args = [ "--readonly" ];
    };
  };
  nixos = {
    providers = [
      "claude"
      "opencode"
    ];
    local = {
      command = "nix";
      args = [
        "run"
        "github:utensils/mcp-nixos"
        "--"
      ];
    };
  };
  context7 = {
    providers = [ "claude" ];
    remote.url = "https://mcp.context7.com/mcp";
  };
  sequential-thinking = {
    providers = [ "claude" ];
    local = {
      command = "npx";
      args = [
        "-y"
        "@modelcontextprotocol/server-sequential-thinking"
      ];
    };
  };
  astro-docs = {
    providers = [ "opencode" ];
    enabled = false;
    remote.url = "https://mcp.docs.astro.build/mcp";
  };

  # Work (hh.ru) servers.
  # Without a personal Jira PAT every tool runs under a shared read account;
  # create/update/transition/comment/link need the PAT.
  jira = {
    providers = [ "opencode" ];
    remote = {
      url = "https://lobechat.pyn.ru/mcp_servers/jira_mcp/mcp";
      headers.Authorization = "Bearer {env:JIRA_MCP_TOKEN}";
    };
  };
  # Confluence PAT. `X-Model-Name` is deliberately not sent, so reads stay
  # masked by the server's Personal Data Checker: that header must name the
  # model actually reading the data, which a static per-server header cannot
  # guarantee when the session model varies.
  wiki = {
    providers = [ "opencode" ];
    remote = {
      url = "https://lobechat.pyn.ru/mcp_servers/wiki_mcp/mcp";
      headers.Authorization = "Bearer {env:WIKI_MCP_TOKEN}";
    };
  };
  onyx = {
    providers = [ "opencode" ];
    remote = {
      url = "https://onyx.pyn.ru/rag-mcp";
      headers.Authorization = "Bearer {env:ONYX_MCP_TOKEN}";
    };
  };
  sourcebot = {
    providers = [ "opencode" ];
    remote = {
      url = "https://sourcebot.pyn.ru/api/mcp";
      headers.Authorization = "Bearer {env:SOURCEBOT_MCP_TOKEN}";
    };
  };
  release-radar = {
    providers = [ "opencode" ];
    remote = {
      url = "https://release-radar.pyn.ru/mcp";
      headers.Authorization = "Bearer {env:RELEASE_RADAR_TOKEN}";
    };
  };
}
