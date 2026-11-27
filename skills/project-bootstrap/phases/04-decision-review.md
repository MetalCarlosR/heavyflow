# Phase 4: decision review

Goal: every recorded decision and every proposal has been looked at once
more and is confirmed, changed, accepted, or rejected, before the tracker is
built on it.

The template is `<plugin>/templates/Documentation/DecisionReview.md`.

## Steps

1. **Topics.** Write the review record with one row per decision document, or
   per group of documents that belong together.
2. **Scope of the review.** Ask the developer how thorough it should be:
   - a full pass, topic by topic;
   - a quick pass, for decisions that the same developer agreed during this
     setup: list them and ask for one confirmation.
   Documents that existed before the setup, proposals that are still open,
   and decisions that only one of several developers took always get the
   full pass. With more than one developer in `team.developers`, every
   developer confirms.
3. **For each topic:** the developer confirms or changes what is decided,
   and accepts, changes, or rejects what is proposed.
4. **Record the outcome** in the topic's own document: mark the decisions as
   confirmed with the review date, move accepted proposals into the agreed
   table, and remove or mark rejected ones. Summarize the outcome in the
   review record, including any work it creates.
5. Proposals that were not reviewed stay proposals. Say so in the record.

## Confirmation

Show the progress table and the outcomes. Ask the developer to confirm that
the review is complete, or to name what is left for later.
