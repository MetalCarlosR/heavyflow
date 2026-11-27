# Phase 5: roadmap and tracker

Goal: milestones with targets, and an implementation tracker whose items
have IDs, dependencies, milestones, and a reference to the decision each
implements.

Templates: `<plugin>/templates/Documentation/Roadmap.md`,
`MilestonePlan.md`, `ImplementationTracker.md`, and `ProjectTracker.md`.

## Steps

1. **Milestones.** Ask the developer for the milestones, in order, and the
   target of each. Add a last milestone for planned work without a date,
   such as `Later`, unless they do not want one. Write the roadmap, and set
   `tracker.milestones` in the config to the same names in the same order,
   with `dueOn` as `YYYY-MM-DD` for those that have a date.
2. **Milestone plan (optional).** Offer to plan the first milestone against
   the available capacity. Estimates are judgments; say who made them.
3. **Items.** Derive the items from the agreed decisions, system by system:
   - one item is one reviewable piece of work, usually one pull request;
   - an ID is a letter for the system and a number, such as `A1`. With the
     developer, choose the letter of each system;
   - list the IDs an item depends on. Dependencies say what must be done
     first, not what is merely related;
   - link the decision or plan the item implements;
   - an item whose decision is not taken yet gets the status
     `Decision needed`; work that is already done gets `Done`; the rest
     `Not started`;
   - no speculative items: every item traces to an agreed decision or to a
     decision that is explicitly needed.
4. **Write the tracker**, one table per system under its own second-level
   heading. A large project may have one tracker per component; list every
   tracker in `tracker.files` of the config.
5. **Summary.** Fill the tracker's summary table and the one-page project
   tracker with the totals. Leave its "Where status lives" section for
   phase 7.
6. **Check.** Run:

   ```text
   powershell -NoProfile -ExecutionPolicy Bypass -File "<plugin>/checks/Invoke-RepoChecks.ps1" -Check TrackerIntegrity,DocumentationLinks
   ```

   Fix every finding. Ask the developer where a fix is a decision.
7. Add the new documents to the index.

## Confirmation

Show the milestones and the tracker: the number of items per system and
milestone, and the items themselves. Ask the developer to confirm the
tracker.
