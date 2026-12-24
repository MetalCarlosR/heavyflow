---
name: next-tasks
description: Use when the developer asks to see again the cards or proposals of the tasks that can be started, when those cards have scrolled out of sight in the chat, or when asked which proposed tasks still wait to be started.
argument-hint: ""
---

# Post the next tasks again

The cards an orchestrator proposes scroll away while other work goes on.
This skill posts them again, at the current point of the conversation, so
that the developer starts a task from a card in front of them.

It starts nothing. A task starts when the developer starts its card or
says so.

It runs in the orchestrator session. Where this session has not acted as
the project's orchestrator, say so in one line and follow
`/heavyflow:orchestrate` instead: it ends with the same proposals.

If the developer asks to start a task they name, rather than to see the
cards, do not post cards: start that card, as "Starting a card on the
developer's word" in
`${CLAUDE_PLUGIN_ROOT}/skills/orchestrate/briefing.md` says.

## 1. Find what can be started now

Start from the tasks you proposed in this conversation that were not
started. The list may be stale, so check it against the tracker the way
the `orchestrate` skill's session procedure does, with its item report:

- leave out a task that was started, finished, or is no longer ready;
- add a task that became ready since, chosen by the skill's own order.

If the report cannot be run, say so and post the tasks you proposed as they
were, marked as not checked.

## 2. Post each task again

Post one proposal for each task, the most urgent first, exactly as
`${CLAUDE_PLUGIN_ROOT}/skills/orchestrate/briefing.md` describes a
proposal: where the environment has session cards, a card whose title ends
with the recommended model and effort and whose brief is complete; where
it has none, the choice the briefing describes.

- Use the brief you wrote before, unless something it states has changed
  since. Then write that part again.
- Where the environment lets you withdraw a proposal, withdraw the earlier
  card of a task after its new card is posted, so that one card stands for
  each task.
- Where the environment limits how many cards one turn may post, post as
  many as it allows and name the others in one line, with their IDs, saying
  that running `/heavyflow:next-tasks` again posts them.

Where this session has a tool whose name ends in `next_tasks`, from the
heavyflow plugin, post the same list to it as well.

## 3. Close

End with one line: how many tasks were posted, and any task that was left
out with its reason. Where a card starts below its recommendation, add the
message from "Cards that start below the recommendation" in `briefing.md`.
Keep it to that, so that the cards stay the last thing in the chat.
