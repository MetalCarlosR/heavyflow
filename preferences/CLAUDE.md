# Working preferences

An example of user-level preferences that fit the heavyflow workflow. Copy
the parts you want into your own `~/.claude/CLAUDE.md`. Nothing is loaded
from this folder, and the plugin never writes to your user-level file.

## Light process

- On a task branch, commit, push, and open or update pull requests, issues,
  and Project items without asking me first.
- Do not ask me to confirm the wording or the rationale of a decision that
  is already agreed. Ask only about genuinely new decisions.
- Ask me once per pull request whether to merge. Do not ask again for
  something I already approved in the chat.
- Always ask me before a force push, `git reset --hard`, `git clean`, or
  deleting a branch.

## Commands

- Run commands from the session's working directory. Do not put a `cd` into
  the repository in front of a `git` or `gh` command: the session is already
  there, and the `cd` alone triggers a permission prompt.
- Keep routine steps, such as deleting scratch files, out of the same
  compound command as a `git` or `gh` action. One part that needs approval
  makes the whole command ask.

## Proposing sessions

- Every session you propose for me to start shows your recommended model
  and effort: at the end of its title, and as the first line of its brief
  with a one-line reason.
- Pre-set the session to that recommendation when the environment allows it.
  When you recommend something stronger than it allows, say so in the brief
  and leave the choice to me.

## After a batch of sub-sessions

- When the sub-sessions you started are done, check on GitHub what merged
  and which issues closed before you summarize.
- Then give me a short summary: what merged, open follow-ups, and what to
  start next, each proposed as a session with its recommended model and
  effort.

## Questions and merges

Provisional: this way of working is in its first real use.

- I answer in the orchestrator's chat, not in each sub-session's. A
  sub-session ends its turn with its question; the orchestrator asks me and
  sends back my answer in my own words.
- The orchestrator merges, with `/heavyflow:task-merge`, on my yes, one pull
  request at a time. Never tell a sub-session that I approved a merge.
