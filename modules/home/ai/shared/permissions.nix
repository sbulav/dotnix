# Single source of truth for AI harness permissions.
#
# Claude evaluates deny > ask > allow. OpenCode V2 uses the last matching
# rule, so keep global rules in a list rather than sorting them by glob.
let
  # --- shared vocabulary: gated identically in both harnesses ---
  destructiveDeny = [
    "rm -rf /*"
    "dd *"
    "mkfs *"
  ];
  # Environment dumps expose injected secrets
  envExposureDeny = [
    "env"
    "env *"
    "printenv"
    "printenv *"
    "set"
    "export -p"
  ];
  # Exact commands only: `git push origin *` also matches deletes, forced
  # refspecs and options after the remote. Claude's Bash hook uses this list.
  routinePush = [
    "git push"
    "git push origin"
    "git push origin HEAD"
    "git push -u origin HEAD"
    "git push --set-upstream origin HEAD"
  ];
  gitAsk = [
    "git remote add *"
    "git remote set-url *"
    "git reset *--hard*"
    "git reset *--merge*"
    "git reset *--keep*"
    "git -* push *"
    "git -* reset *--hard*"
  ];
  systemMutationAsk = [
    "sudo *"
    "nixos-rebuild *"
  ];
  forgejoActionsAsk = [
    "fj-ex actions cancel *"
    "fj-ex actions trigger *"
  ];
  # fj mutations that are hard to undo. `-R <remote>` sits between the group
  # and the subcommand, hence the second pattern of each pair. `fj pr merge`
  # is allowed on purpose.
  forgejoMutationAsk = [
    "fj milestone delete *"
    "fj milestone * delete *"
    "fj repo labels delete *"
    "fj repo labels * delete *"
  ];

  # --- claude-only extras ---
  claudeGitAllow = [
    "git clone *"
    "git fetch *"
    "git add *"
    "git checkout *"
    "git commit *"
    "git merge *"
    "git pull *"
    "git rebase *"
    "git reset *"
    "git restore *"
    "git stash *"
    "git switch *"
  ];
  claudeFileAllow = [
    "cp *"
    "mv *"
    "chmod *"
  ];
  commonAsk =
    gitAsk
    ++ forgejoActionsAsk
    ++ forgejoMutationAsk
    ++ [
      "rm *"
      "chown *"
    ];
  claudeAsk = [
    "curl *"
    "git push *--force*"
    "git push *-f"
    "git push *-f *"
    "git push *+*"
    "git push *://*"
    "git push *git@*"
  ];
  claudeEnvDeny = [ "declare -p *" ];

  # --- opencode-only extras ---
  # MCP tools that write to Jira/Confluence under the user's token, keyed by
  # opencode's `<server>_<tool>` permission action.
  opencodeMcpWriteAsk = [
    "jira_create_jira_issue"
    "jira_update_jira_issue"
    "jira_transition_jira_issue"
    "jira_add_jira_comment"
    "jira_add_jira_issue_link"
    "wiki_create_wiki_page"
  ];

  bashify = map (c: "Bash(${c})");
  rule = action: effect: resource: { inherit action effect resource; };
  shellRules = effect: map (rule "shell" effect);
  scratch = "/tmp/opencode";
in
{
  inherit routinePush;

  claude = {
    defaultMode = "auto";
    additionalDirectories = [ scratch ];
    allow = [
      "Glob"
      "Grep"
      "Read"
      "Read(~/.ssh/config)"
      "Task"
      "TodoWrite"
      # Git — safe read-only ops
      "Bash(git status)"
      "Bash(git log *)"
      "Bash(git diff *)"
      "Bash(git show *)"
      "Bash(git branch *)"
      "Bash(git remote *)"
      # Forgejo via fj — deletes ask (forgejoMutationAsk)
      "Bash(fj issue *)"
      "Bash(fj pr *)"
      "Bash(fj milestone *)"
      "Bash(fj repo labels *)"
      "Bash(fj whoami*)"
      # Forgejo Actions via fj-ex
      "Bash(fj-ex actions rerun *)"
      "Bash(fj-ex actions runs *)"
      "Bash(fj-ex actions jobs *)"
      "Bash(fj-ex actions logs *)"
      "Bash(fj-ex actions wait *)"
      "Bash(fj-ex actions workflows *)"
      # Basic filesystem
      "Bash(ls *)"
      "Bash(mkdir *)"
      # Nix tooling
      "Bash(nix *)"
      "Bash(nixos-option *)"
      "Bash(systemctl list-units *)"
      "Bash(systemctl list-timers *)"
      "Bash(systemctl status *)"
      "Bash(journalctl *)"
      "Bash(claude --version)"
      "WebFetch(domain:github.com)"
      "WebFetch(domain:raw.githubusercontent.com)"
    ]
    ++ bashify (claudeGitAllow ++ routinePush ++ claudeFileAllow);
    ask = bashify (commonAsk ++ claudeAsk);
    deny = bashify (destructiveDeny ++ envExposureDeny ++ claudeEnvDeny ++ systemMutationAsk);
  };

  opencode = [
    (rule "edit" "allow" "*")
    (rule "webfetch" "allow" "*")
    (rule "external_directory" "ask" "*")
    (rule "external_directory" "allow" "~/.ssh/config")
    (rule "external_directory" "allow" "${scratch}/*")
    (rule "external_directory" "allow" "/private${scratch}/*")
    (rule "shell" "allow" "*")
  ]
  ++ shellRules "ask" (commonAsk ++ systemMutationAsk ++ [ "git push *" ])
  ++ shellRules "allow" routinePush
  ++ shellRules "deny" (destructiveDeny ++ envExposureDeny)
  ++ map (action: rule action "ask" "*") opencodeMcpWriteAsk;

  # Reusable per-agent fragments for opencode agent definitions.
  #
  # opencode appends an agent's rules to the global ones and the last match
  # wins, so an agent block lists only what it tightens. An "allow" there,
  # "*" above all, silently cancels the global ask and deny rules.
  opencodeAgents = {
    # Read-and-commit agents (committer, nix-expert) don't publish silently.
    gitCareful = {
      edit = "deny";
      webfetch = "deny";
      bash = {
        "git push *" = "ask";
        "git commit --amend *" = "ask";
        "git tag -a * -m *" = "ask";
        "git rebase *" = "deny";
        "git reset *" = "deny";
        "rm -rf *" = "deny";
      };
    };
  };
}
