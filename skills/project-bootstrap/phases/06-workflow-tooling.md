# Phase 6: workflow documents and tooling

Goal: the documents that describe how work is done here, and the settings,
optional hook, and pull request workflow that go with them.

Templates: `<plugin>/templates/Documentation/TeamWorkflow.md`,
`OrchestratorGuide.md`, `AgentTooling.md`, `RepoChecks.md`, `ReviewFocus.md`,
`<plugin>/templates/claude/`, and `<plugin>/templates/github/`.

## Steps

1. **Team and approval.** Decide with the developer how a pull request is
   approved before it merges. Each row is a choice they make; offer the
   default and what the others mean:

   | Question | Choices | Config |
   | --- | --- | --- |
   | Who are the developers? | Their GitHub logins. Confirm or correct what phase 0 recorded. | `team.developers` |
   | What approves a pull request? | `auto`, the default: the reviewer agent's report while there is one developer, another developer's review once there are two or more. `reviewer`: always the reviewer agent's report; developers may review, but the merge does not wait for them. `review`: always another developer's review. | `merge.approval` |
   | How many developers must approve? | `1` by default. Only asked when the approval is, or can become, a review. It cannot be more than the number of other developers. | `merge.approvals` |
   | Whom does `/heavyflow:task-finish` ask for a review? | `others`, the default: every other developer. `none`: nobody; the team requests reviews by hand, or does not want them. Or a list of logins, such as one lead. | `merge.requestReview` |
   | Should GitHub itself enforce the gate? | No, the default: the gate holds for merges made with `/heavyflow:task-merge`. Yes: phase 7 offers a branch protection rule. | Recorded in the team workflow |

   For one developer who plans to stay alone, do not walk through the
   table: say that the defaults mean "the reviewer agent's report approves,
   nobody is asked for a review, GitHub enforces nothing", and ask once
   whether to keep them.

   These are decisions about how the team works, so none is settled for
   the developer. With several developers, every developer agrees to them,
   as for any agreed decision.
2. **Team workflow.** Write it from the template, with the base branch, the
   developers, and the date, and its "Merge gate" section from the answers
   above. It describes what the heavyflow skills do; if the developer wants
   a rule changed, tell them which skill behaviour would then no longer
   match, and record their decision.
3. **Orchestrator guide.** Fill in this project's facts: the project at a
   glance, the document map with every decision document, the critical path
   between systems, what must not run in parallel, and the table of models
   and effort from the config's `models`.

   What may run in parallel is said in one place, the orchestrator guide.
   If the roadmap or the milestone plan from phase 5 says that items run in
   parallel, check each such pair against this guide's rule: items that
   change the same files do not run in parallel. Where they disagree,
   correct the plan with the developer now; do not leave two documents that
   say different things.
4. **Review focus (optional).** Ask whether the project has rules that
   matter in review and that no script checks. If so, write them from the
   agreed decisions and set `documents.reviewFocus` in the config.
5. **Protective hook.** Ask whether the project has paths agents must never
   edit by hand, such as build output, pinned third-party code, or generated
   files. If so:
   - write each as a rule in `protectedPaths` of the config: a pattern and
     the reason shown when an edit is blocked. A pattern ending in `/` covers
     a folder; `*` matches any characters, also across folders;
   - copy `Protect-Paths.ps1` and `Test-ProtectPaths.ps1` from
     `<plugin>/templates/claude/hooks/` to `.claude/hooks/`;
   - run the test:
     `powershell -NoProfile -ExecutionPolicy Bypass -File .claude/hooks/Test-ProtectPaths.ps1`.
6. **Settings.** Write `.claude/settings.json` from
   `<plugin>/templates/claude/settings.json`:
   - replace `<owner>`, `<repository>`, and `<baseBranch>`;
   - add an allow rule for each validation command, for the tool its `shell`
     names in the output of `Get-WorkflowConfig.ps1`: `PowerShell(...)` for
     `powershell`, `Bash(...)` for `bash`, ending in ` *`. Do not add a rule
     for the other tool: it would allow a command where it is known to fail.
     A command that starts a PowerShell script has the shell `bash`, because
     the PowerShell tool asks every time a script is started, whatever the
     rules say; that is also why the template allows the heavyflow scripts
     for the Bash tool only;
   - remove the `hooks` block if no hook was installed;
   - if the project already has a `.claude/settings.json`, merge into it and
     show the developer the result; do not replace their rules.
   Tell the developer that `gh pr merge` is allowed without a prompt because
   `/heavyflow:task-merge` asks in the chat first, and that they can move
   that rule to the ask list.
7. **The project's own checks.** If the project has, or wants, scripted
   checks of its own, such as rules about which code may use what, note their
   folder in `checks.projectChecks` of the config. Writing such a check is a
   tracker item, not part of the setup.
8. **Pull request workflow.** Read `repository` and `version` from
   `<plugin>/.claude-plugin/plugin.json`.
   - If `repository` names the plugin's public GitHub repository, write
     `.github/workflows/RepoChecks.yml` from the template, with
     `<heavyflow-repository>` as that repository's `owner/name` and
     `<heavyflow-tag>` as the release tag of that version, which is `v`
     followed by the version, such as `v0.1.0`, and set
     `merge.requiredChecks` in the config to `["Repository checks"]`.
   - If it does not, skip the workflow file, leave `merge.requiredChecks`
     empty, and tell the developer that the checks then run only locally and
     in the reviewer.
9. **Other required checks.** Ask whether the project has, or will have,
   other pull request checks that must pass before a merge, such as a build
   and test workflow, and add each to `merge.requiredChecks` by the name
   GitHub shows for it. If its workflow skips some changes, such as
   documentation-only ones, write the entry as an object with the same paths:
   `{ "name": "<check name>", "unlessOnlyPaths": ["Documentation/", "*.md"] }`.
   A required check that is missing or skipped otherwise blocks the merge.
10. **Guides.** Write the agent tooling guide and the repository checks guide
   to match what was installed. Add all new documents to the index, and set
   `documents.teamWorkflow`, `documents.orchestratorGuide`, and
   `documents.reviewAgainst` in the config to their actual paths.
11. **Check.** Run the checks and fix every finding:

   ```text
   powershell -NoProfile -ExecutionPolicy Bypass -File "<plugin>/checks/Invoke-RepoChecks.ps1"
   ```

Claude Code watches the settings files and applies an edit to the running
session, also for a `.claude/settings.json` that did not exist when the
session started. The permission rules and the hook therefore apply in this
session as soon as the files are written; no new session is needed, and
this session can go on to orchestrate. Do not tell the developer otherwise.
If a command that a rule allows still asks, or an edit to a protected path
is not blocked, report what happened; a new session is then the fallback.

## Confirmation

Show the team and approval settings, the list of generated files, the
permission rules, and the hook's rules. Ask the developer to confirm them.
