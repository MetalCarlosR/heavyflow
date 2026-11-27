---
name: task-finish
description: Use when the implementation on a task branch is complete and its draft pull request should be validated, reviewed, and marked ready, or when a brief says to finish with task-finish.
argument-hint: ""
---

# Finish the current task

Work on the current branch: `<prefix>/<ID>-<description>`, created by
`/heavyflow:task-start`, or `<prefix>/<description>` for work without a
tracker item.

Run each `git` and `gh` command on its own, from the working directory, with
no `cd` in front. Pushes and edits to the pull request need no question to
the developer.

Run the heavyflow scripts with the Bash tool, exactly as written and each as
a command of its own, with no `cd` in front and nothing chained after it. A
permission rule can then allow them; the PowerShell tool asks every time a
script is started, and refuses when nobody can answer. If a script cannot be
run, say so and stop: do not replace it with commands of your own.

## 1. Identify the task

1. Read the project's config:

   ```text
   powershell -NoProfile -ExecutionPolicy Bypass -File "${CLAUDE_PLUGIN_ROOT}/scripts/Get-WorkflowConfig.ps1" -Require repository
   ```

   If the output is lines that start with `heavyflow config:`, show them and
   stop. Otherwise keep `config.repository`, `config.validation.commands`,
   `config.models.reviewer`, and `config.documents`.
2. Read the branch with `git branch --show-current`. If it is the base
   branch, stop.
3. Read the pull request:
   `gh pr view --json number,title,body,isDraft,url,headRefOid`. If there is
   none, stop and suggest `/heavyflow:task-start` for tracker work, or
   opening a pull request by hand for other work.
4. Take the tracker ID from the branch name (`<prefix>/<ID>-...`), or else
   from a pull request title that starts with `<ID>: `. Work without a
   tracker item has no ID: skip the issue steps and do everything else.
5. With an ID, read the issues the body links (`Closes #<n>` or
   `Partial: #<n>`) and the decision documents they refer to.

## 2. Validate

1. Run every command in `config.validation.commands`, in order, from the
   repository root. Each one must succeed. A command that starts a
   PowerShell script is run with the Bash tool, like the heavyflow scripts.
2. If one fails, fix the cause and run it again, or stop and report. Never
   mark a pull request ready with a failing command, and never weaken a
   command or a test to make it pass.
3. If the config lists no commands, say so in the report: nothing was built
   or tested.

## 3. Documentation

1. Look at `git diff origin/<baseBranch>...HEAD` and update the
   current-state guides that describe what changed: behaviour, build steps,
   interfaces, or usage. The place is the document of the component that
   changed, under the documentation folder (`documents.root` in the
   config), or the one the brief names. If the component has no document
   yet, create it where the project's conventions say and add it to the
   documentation index.
2. Write what is true after the change: what exists, how it is used, its
   requirements and limits. Do not add a log of what was changed; the pull
   request and the Git history are that record.
3. Do not change an agreed decision document unless the developer approved
   the change in this task; if they did, say so in the pull request body.

## 4. Checks and review

1. Run the checks and fix every finding:

   ```text
   powershell -NoProfile -ExecutionPolicy Bypass -File "${CLAUDE_PLUGIN_ROOT}/checks/Invoke-RepoChecks.ps1"
   ```

2. Commit outstanding work. Subjects start with `<ID>: ` for tracker work
   and have no prefix otherwise; they are at most 72 characters and
   imperative. End each message with the agent's `Co-Authored-By` line.
3. Run the `heavyflow:reviewer` agent on this branch, once, with the model
   and effort in `config.models.reviewer`. Fix every `blocking` finding and
   commit. Only if there were blocking findings, run the reviewer once more;
   if it still reports one, stop and tell the developer. Do not ask the
   developer about anything else in this step.
4. Update the pull request body (`gh pr edit <number> --body-file <file>`):
   tick every objective that is done (`- [x]`), leave the others unchecked
   with a word on why, and add every `major` and `minor` finding as an
   unchecked follow-up item, so the developer can choose which to do. Fix a
   finding right away only when it is a quick, local correction.
5. Keep the final report text exactly as the reviewer produced it.

## 5. Ready the pull request

1. `git push`, without asking.
2. `gh pr ready <number>`
3. Post the final reviewer report as a comment, through a file:
   `gh pr comment <number> --body-file <file>`. Its first line names the
   reviewed commit; `/heavyflow:task-merge` relies on that line and on the
   `Result:` line.
4. List the collaborators:
   `gh api repos/<owner>/<name>/collaborators --jq ".[].login"`. If there are
   two or more, request review from the one who is not the author:
   `gh pr edit <number> --add-reviewer <login>`.

## 6. Report

Report what was verified (each validation command, the checks, the
reviewer's result) and what was not, the follow-ups added, and the pull
request URL. Do not wait for the pull request's checks to finish: a session
cannot keep watching them. Say that they were still running, if they were.

When the brief says the orchestrator merges, stop there: do not merge and do
not ask the developer to merge. Otherwise say that
`/heavyflow:task-merge` merges it once its gate is met.
