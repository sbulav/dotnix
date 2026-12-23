let
  workflow = import ../../shared/workflow/skill/plan-to-issues.nix;
in
{
  inherit (workflow) description;
  mode = "subagent";
  model = "hhdev-glm5-fp8/zai-org/GLM-5.3-Flash";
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
  };

  system_prompt = workflow.content;
}
