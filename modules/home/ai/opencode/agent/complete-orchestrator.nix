let
  workflow = import ../../shared/workflow/skill/complete.nix;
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
      "git branch -d *" = "ask";
    };
  };

  system_prompt = workflow.content;
}
