let
  workflow = import ../../shared/workflow/skill/ship.nix;
in
{
  inherit (workflow) description;
  mode = "subagent";
  temperature = 0.1;

  tools = {
    read = true;
    write = false;
    edit = false;
    grep = true;
    glob = true;
    bash = true;
  };

  permission = {
    edit = "deny";
    webfetch = "deny";
    bash = {
      "git add *" = "ask";
      "git commit *" = "ask";
    };
  };

  system_prompt = workflow.content;
}
