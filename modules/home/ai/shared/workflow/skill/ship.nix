let
  forgejo = (import ../templates.nix).forgejoConventions;
in
{
  name = "ship";
  version = "1.3.1";
  description = "Prepare commit and PR for the current issue branch. Posts handoff before commit and PR approval gates.";
  "disable-model-invocation" = true;
  allowed-tools = [
    "Read"
    "Grep"
    "Glob"
    "Bash"
    "Task"
    "Skill"
  ];
  content = ''
    Work from the current repo and current issue branch only.

    Goal: prepare a commit and a Forgejo PR without performing either one until the user approves.

     Hard rules:
     - Extract the Forgejo issue number from the current branch or ask the user.
     - Post `AI-HANDOFF` before asking for commit approval.
     - Post `AI-HANDOFF` before asking for PR approval.
     - Ask before `git commit`.
     - Ask before `fj pr create`.
     - Push only when the user asks for it. For the same branch name on
       `origin`, use `git push origin HEAD` or `git push -u origin HEAD`
       when setting the upstream. Honor an explicit destination or refspec.

    ${forgejo}

     Steps:
     1. Inspect branch, working tree, staged changes, and unpushed commits.
        - Run `git status` and `git diff --cached` before committing. Preserve
          other sessions' staged changes; if present, stop before the commit
          and explain the conflict. Stage only task paths, never `git add -A`
          or `git commit -a`. Recheck the staged diff immediately before commit.
     2. Load the Forgejo issue for the current repo only.
     3. Promotion gate — read the issue's latest `AI-HANDOFF` **Decision log** and test each entry against the `domain-modeling` bar: hard to reverse, surprising, and a real trade-off (a rejection with a load-bearing reason also counts). For any survivor, invoke the `domain-modeling` skill to write it into AGENTS.md so it lands in this same commit. Most handoffs promote nothing — skip silently.
     4. Draft a commit message with `Refs #<issue>` in the footer if appropriate.
     5. Post a handoff with status `ready-for-commit` using `fj issue comment`.
     6. Ask whether to commit.
     7. If committed, draft the PR:
        - title: `#<issue> <TPL-if-any> <human title>`
        - body, in this order, prose kept brief and in the `## Vocabulary`
          terms of AGENTS.md:
          - `Closes #<issue>`
          - **Summary** — the smallest visual that makes the change clear,
            beside the one or two sentences it supports: a shallow file tree
            for responsibility moves, a call tree for control flow, pseudocode
            for logic, a diff sketch when the surrounding shape already exists,
            Mermaid for interaction between parts. Pick one; rarely two.
          - **Evidence** — before and after. The test or check that was red
            and is now green, with the command named; a screenshot when the
            change is visual.
          - **Merge danger** — `Door:` one-way or two-way, with the reason
            when one-way (a revert does not undo it: migrated data, rotated
            secret, changed on-disk state). `Blast radius:` which hosts,
            homes or consumers the merge reaches, and what breaks for them if
            it is wrong.
     8. Post a handoff with status `ready-for-pr` using `fj issue comment`.
     9. Ask whether to create the PR. Create it with `fj pr -R <forgejo-remote> create --base <base> --body $'...' "<title>"`; head defaults to the current branch, and a call without `--body` opens an editor.
     10. If PR is created, post a handoff with status `pr-open` including the PR URL.

    Use the current repo only.
  '';
}
