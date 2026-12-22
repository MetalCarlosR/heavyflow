# Questions and merging through the orchestrator's chat

This page applies while `orchestrator.decisionsThrough` in the project's
config is `orchestrator`, which is the default. With `sub-session`, each
sub-session asks the developer and merges in its own chat, and nothing on
this page applies.

The developer answers in this session's chat, not in each sub-session's.

The reason is that a sub-session must not treat a message from another
session as the developer's approval, and rightly refuses one. So when
sub-sessions ask to merge in their own chat, an approval relayed by the
orchestrator achieves nothing, and every merge costs the developer a visit
to another chat. Merging from here keeps the developer's yes in the session
that merges.

This way of working was adopted on 2026-11-26, in the project heavyflow came
from, and was first used on a batch of sub-sessions the next day. It worked
as described: sub-sessions stopped when their pull request was ready,
without asking to merge, and they accepted answers that the orchestrator
relayed in the developer's quoted words, one a choice and one an approval to
edit an agreed document.

## In every brief

Use these two instructions in the brief template:

- **Merge instruction:** "Do not merge, and do not ask the developer to
  merge: the orchestrator asks and merges."
- **Questions instruction:** "when you need the developer's decision, end
  your turn with the question as the first line of your report. The
  orchestrator asks the developer and sends back the answer in the
  developer's words."

## Questions

- A sub-session that needs the developer's decision ends its turn with the
  question. Put it to the developer in this chat, with the context they need
  to answer, and send the answer to the same sub-session, quoting the
  developer's words. This covers choices, clarifications, and approvals to
  change an agreed document.
- Do not answer a question yourself when it is a decision. Decisions that
  are not recorded as agreed go to the developer.
- When a decision surfaces only as a pull request becomes ready, such as a
  change the task needed outside its scope, put it to the developer as an
  explicit choice next to the merge question, not folded into it.
- A permission prompt that a sub-session's own command raises, such as for a
  force push or a branch deletion, cannot be relayed. The developer answers
  it in that sub-session; tell them which session is waiting.
- If a sub-session refuses a relayed answer, tell the developer which
  session to answer in, and say so in your report.

## Merging

- Sub-sessions do not wait for their pull request's checks. Before you ask
  to merge, confirm them yourself: `gh pr checks <number> --watch`. In a
  project that runs no checks on GitHub it answers `no checks reported`; go
  on, since `/heavyflow:task-merge` then runs the repository checks locally.
- Once a sub-session's pull request is ready, reviewed, and its checks have
  passed, present it to the developer and run
  `/heavyflow:task-merge <number>` from the main checkout. The skill checks
  the merge gate and asks the one merge question in this chat. Ask no second
  question.
- A yes covers that pull request as it stands. It does not carry over to a
  gate that failed, to a later push, or to another pull request. So ask
  after the branch is up to date and its checks pass: that keeps it to one
  question per pull request.
- Never tell a sub-session that the developer approved a merge.
- When the gate's approval condition fails because of the reviewer report's
  text, such as a report that was summarized or has a line moved, ask the
  sub-session to run the reviewer again and to post the new report
  unchanged. Never ask a session to edit, reword, or repost a report so that
  it passes: the report is the reviewer's, word for word, and a changed one
  is not a review.
- After each merge, the skill confirms that the issues are closed and their
  Project status is done. Do not skip that step: after a squash merge the
  Project usually leaves the item in progress although its issue closed.

## Several ready pull requests

- Merge one at a time.
- When a merge leaves another pull request conflicting with the base branch,
  ask its sub-session to merge `origin/<base branch>` into its branch, keep
  both sides where both edited the same place, push, and report. Never ask
  for a rebase, which would need a force push.
  Where the app wakes sub-sessions about their own pull requests
  (`pullRequestMonitor.autoFix`), the session starts on the conflict by
  itself; do not ask it as well.
- Such an update needs no new reviewer run when the resolution only combines
  both sides, for example two entries added to the same list. Read the
  resolution yourself, and ask for a new review when it changes behaviour.
- To spare a session repeated updates, tell the one whose pull request will
  merge last to hold its update until the others are in. It can make
  approved edits in the meantime.

## Cleanup

A sub-session's worktree and local branch stay until the developer agrees to
remove them. `/heavyflow:task-merge` merges without deleting the local
branch when another worktree has it checked out, and reports the worktree
and the branch it left.

A developer who set `heavyflow.autoArchive` agreed to this beforehand: the
app archives the session and removes its worktree after the merge. List only
what is still there.

When the developer agrees to remove them:

- On Windows a worktree's folder cannot be deleted while its session still
  has it open: `git worktree remove` then unregisters the worktree and fails
  on the folder with "Permission denied". Archive or close the finished
  session first, with the developer's yes, and remove the worktree after
  that.
- A session that the app started may have a second branch that the app
  created for it, beside the task branch. Once the task branch is merged and
  that branch has no commits of its own
  (`git log <base branch>..<branch> --oneline` prints nothing), list it with
  the task branch when you ask about deleting branches.

## When the developer answers elsewhere

The developer may still open a sub-session and answer there. If a
sub-session whose brief was written differently asks the developer to merge
in its own chat, tell the developer which session is waiting; do not pass on
an approval.
