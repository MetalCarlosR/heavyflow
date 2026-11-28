# Phase 9: verification

Goal: show that the pieces work together, and hand the project over.

Nothing in this phase changes the project, apart from recording the phase as
completed.

## Steps

1. **Config.**

   ```text
   powershell -NoProfile -ExecutionPolicy Bypass -File "<plugin>/scripts/Get-WorkflowConfig.ps1" -Require repository,project,tracker
   ```

2. **Checks.**

   ```text
   powershell -NoProfile -ExecutionPolicy Bypass -File "<plugin>/checks/Invoke-RepoChecks.ps1"
   ```

3. **Items.** List every item with its state:

   ```text
   powershell -NoProfile -ExecutionPolicy Bypass -File "<plugin>/scripts/Get-WorkflowItem.ps1" -All
   ```

   Report the summary: how many items are ready, in progress, blocked, and
   waiting for a decision.
4. **A ready item.** For one item the list reports as ready, do what
   `/heavyflow:task-start <ID> --check` does: report its issue, its
   milestone, the branch that would be created, and the documents it refers
   to. Change nothing.
5. **Hook.** If the hook was installed, run its test:
   `powershell -NoProfile -ExecutionPolicy Bypass -File .claude/hooks/Test-ProtectPaths.ps1`.
6. **Validation commands.** Run each command in `validation.commands` once,
   with the tool its `shell` names, if the environment allows, and report
   the result.
7. **Documents that must agree.** Read the roadmap, the milestone plan, and
   the orchestrator guide side by side for what they say about order and
   about running items in parallel, and the project tracker and the agent
   tooling guide for what they say the heavyflow commands do. Report every
   place where two of them disagree; the developer decides which is right.

## Report

Tell the developer:

- what is set up: the documents, the config, the settings, the Project with
  its URL, the number of issues, and the views;
- what each step above printed, and anything that failed or could not be
  run;
- what is left for them: lines the setup scripts marked `For the developer:`,
  proposals still open, and items that need a decision;
- how to continue: run `/heavyflow:orchestrate` to plan work with
  sub-sessions, or `/heavyflow:task-start <ID>` to work on one item in the
  session itself. Both work in this session: the settings and the hook
  written by the setup already apply here. A new session is a choice, not a
  need; it starts with a short context and reads everything from the
  documents;
- for a project with several developers: the others do not run the setup.
  Each installs the plugin and asks `/heavyflow:project-bootstrap status`
  what is left for them, which checks their sign-in, their access to the
  repository and the Project, and their branch prefix.
