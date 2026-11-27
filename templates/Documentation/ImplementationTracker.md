# <Component> implementation tracker

<!-- heavyflow: guidance for the project-bootstrap skill, phase 5.

Write one table per system, each under its own second-level heading; the
heading becomes the item's System on the GitHub Project, so it must not
contain a comma. Rules for rows:

  - An ID is a letter for the system and a number, such as A1, matching
    tracker.idPattern in the config. IDs are unique across all trackers and
    are never reused or renumbered.
  - An item is one reviewable piece of work, usually one pull request. Its
    text must not contain the | character.
  - The milestone is one of the names in tracker.milestones of the config.
  - Status is Not started, In progress, Decision needed, or Done.
  - Depends on lists IDs, separated by commas.
  - Reference links the decision or plan the item implements.

Add an item only when an agreed decision creates the work. Before GitHub
exists the table has a Status column, as below. Phase 7 turns the items into
issues and replaces that column with an Issue column; then also replace the
Status row of "How to use this tracker" with the Issue row given in the
comment there. Delete every comment like this one. -->

**Status:** Roadmap of planned <component> work, created <YYYY-MM-DD>.
**Scope:** Planned work per system: its milestone, status, dependencies, and
the decision it implements. It does not describe how implemented features
behave; that belongs in the current-state guides.

## How to use this tracker

| Column | Meaning |
| --- | --- |
| **ID** | A letter for the system and a number. IDs are never reused or renumbered. |
| **Item** | One reviewable piece of work. |
| **Milestone** | The milestone the item belongs to; see the [roadmap](Roadmap.md). |
| **Status** | `Not started`, `In progress`, `Decision needed`, or `Done`. An item marked `Decision needed` must be discussed and recorded before implementation. |
| **Depends on** | Item IDs that must be done first. |
| **Reference** | The decision or plan the item implements. |

<!-- After phase 7, replace the Status row above with:

| **Issue** | The item's GitHub issue, titled `<ID>: <item>`. Its Project status is `Todo`, `In progress`, `Decision needed`, or `Done`. Merging the pull request that closes the issue marks it `Done`. |

and add, below the table:

Issues are the only place that tracks status, assignment, and completion.
This file is the roadmap: which items belong to each milestone, their
dependencies, and the decision each implements. When an item is added, give
it an empty issue cell and run `/heavyflow:tracker-sync`, which creates its
issue and Project item and writes the link here. Update the totals in the
[project tracker](ProjectTracker.md) in the same change. -->

Add items when an agreed decision creates new work. Do not add speculative
features. When an item is done, update the relevant current-state guide as
well.

## Summary

| System | <M1> items | Later items |
| --- | --- | --- |
| [<System name>](#system-name) | <n> | <n> |

## <System name>

| ID | Item | Milestone | Status | Depends on | Reference |
| --- | --- | --- | --- | --- | --- |
| A1 | <First item> | <M1> | Not started | | [<Decision>](<Document>.md) |
| A2 | <Second item> | <M1> | Not started | A1 | [<Decision>](<Document>.md) |
