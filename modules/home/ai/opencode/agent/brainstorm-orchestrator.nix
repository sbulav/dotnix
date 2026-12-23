let
  workflow = import ../../shared/workflow/skill/brainstorm.nix;
in
{
  inherit (workflow) description;
  mode = "subagent";
  model = "hhdev-glm5-fp8/zai-org/GLM-5.3-Flash";
  temperature = 0.2;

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
