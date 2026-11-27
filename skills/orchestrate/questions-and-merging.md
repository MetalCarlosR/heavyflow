# Questions and merging through the orchestrator's chat

**Provisional.** This way of working was adopted on 2026-11-26, in the
project heavyflow came from, and is in its first real use. What is not yet
verified is marked below. It applies while `orchestrator.decisionsThrough`
in the project's config is `orchestrator`, which is the default; with
`sub-session`, each sub-session asks the developer and merges in its own
chat, and nothing on this page applies.

The developer answers in this session's chat, not in each sub-session's.

The reason is that a sub-session must not treat a message from another
session as the developer's approval, and rightly refuses one. So when
sub-sessions ask to merge in their own chat, an approval relayed by the
orchestrator achieves nothing, and every merge costs the developer a visit
to another chat. Merging from here keeps the developer's yes in the session
that merges.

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
  developer's words. This covers choices and clarifications.
- Do not answer a question yourself when it is a decision. Decisions that
  are not recorded as agreed go to the developer.
- A permission prompt that a sub-session's own command raises, such as for a
  force push or a branch deletion, cannot be relayed. The developer answers
  it in that sub-session; tell them which session is waiting.
- **Not yet verified:** whether sub-sessions accept every relayed answer. If
  one refuses a relayed answer, tell the developer which session to answer
  in, and say so in your report.

## Merging

- Once a sub-session's pull request is ready and reviewed, present it to the
  developer and run `/heavyflow:task-merge <number>` from the main checkout.
  The skill checks the merge gate and asks the one merge question in this
  chat. Ask no second question.
- A yes covers that pull request as it stands. It does not carry over to a
  gate that failed, to a later push, or to another pull request.
- Never tell a sub-session that the developer approved a merge.

## Several ready pull requests

- Merge one at a time.
- When a merge leaves another pull request conflicting with the base branch,
  ask its sub-session to merge `origin/<base branch>` into its branch, and
  wait for its checks. Never ask for a rebase, which would need a force push.
- Such an update needs no new reviewer run when the resolution only combines
  both sides, for example two entries added to the same list. Read the
  resolution yourself, and ask for a new review when it changes behaviour.

## Cleanup

A sub-session's worktree and local branch stay until the developer agrees to
remove them. `/heavyflow:task-merge` leaves a branch that another worktree
has checked out and reports it.

## When the developer answers elsewhere

The developer may still open a sub-session and answer there. If a
sub-session whose brief was written differently asks the developer to merge
in its own chat, tell the developer which session is waiting; do not pass on
an approval.
