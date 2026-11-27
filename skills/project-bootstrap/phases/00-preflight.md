# Phase 0: preflight

Goal: know that the tools work, learn what the project already has, let the
developer choose the models and effort range, and write the config.

## Steps

1. **Repository.** Run `git rev-parse --show-toplevel`. If this is not a Git
   repository, ask the developer whether to run `git init` here; do nothing
   else until they answer.
2. **Tools.** Run `git --version` and `gh --version`. The GitHub CLI must be
   2.72 or newer. If it is missing, give the developer the install command
   (`winget install --id GitHub.cli`) and wait.
3. **Sign-in.** Run `gh auth status`. If it reports no signed-in account, or
   the token scopes do not include `project`, tell the developer to run
   `gh auth login` or `gh auth refresh -s project` themselves. GitHub is not
   needed before phase 7, so the developer may choose to continue and sign
   in later; note that in the phase plan.
4. **Survey.** Look at what exists and summarize it: a charter (`AGENTS.md`,
   `CLAUDE.md`, a README), a documentation folder and what it holds, build
   and test files, a Git remote, and, when signed in and a remote exists,
   whether the repository already has issues or a GitHub Project.
5. **Ask the developer.** Offer each default and let them change it:
   - the documentation folder (default `Documentation`) and the language of
     the documents (default English);
   - the base branch (default: the repository's current default branch);
   - the GitHub repository, as owner and name, when a remote shows it;
     otherwise it stays unset until phase 7;
   - **the models and the effort range for this project**: which models the
     orchestrator recommends from, the lowest and the highest effort it
     recommends, and the reviewer's model and effort. The standard is the
     models `Opus 5.5` and `Fable`, effort from `high` to `max`, and the
     reviewer on `fable` at `xhigh`. If this environment offers other models,
     show the ones it offers. Efforts are `low`, `medium`, `high`, `xhigh`,
     `max`;
   - where the developer answers questions and merge requests from
     sub-sessions: in the orchestrator's chat (default) or in each
     sub-session's own chat;
   - their branch prefix, a short lowercase name, if
     `git config --get heavyflow.branchPrefix` is empty. Store it with
     `git config --local heavyflow.branchPrefix <name>`;
   - whether setup work is committed directly on the base branch or on a
     branch such as `<prefix>/heavyflow-setup`. Until phase 7 the project has
     no pull request pipeline, so either is reasonable.
6. **Write the config.** Copy `<plugin>/templates/heavyflow.json` to
   `.claude/heavyflow.json` and fill in what is known:
   - `repository`, `documents`, `models`, and `orchestrator.decisionsThrough`
     from the answers;
   - `project.owner` as the repository owner, `project.number` as `0`, and
     `project.title` as the developer wants the Project called;
   - `tracker.files`, `tracker.milestones`, `validation.commands`, and
     `merge.requiredChecks` as empty lists. Later phases fill them;
   - leave no `<...>` placeholder: remove a value that is not known yet, so
     its default applies.
7. **Check the config.** Run
   `powershell -NoProfile -ExecutionPolicy Bypass -File "<plugin>/scripts/Get-WorkflowConfig.ps1"`.
   It must print the config as JSON; fix what it reports otherwise.
8. **Ignore file.** Add `.claude/settings.local.json` and
   `.claude/worktrees/` to `.gitignore` if they are missing.
9. **Phase plan.** List phases 1 to 9. For each, say what the project already
   has and whether you propose to keep it, adapt it, or write it new.

## Confirmation

Show the phase plan, the models, the effort range, and the config file. Ask
the developer to confirm all of it.
