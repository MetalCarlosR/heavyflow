# Phase 3: architecture and decisions

Goal: one decision document per architecture topic, each stating what is
agreed and what is only proposed.

The template is `<plugin>/templates/Documentation/DecisionRecord.md`.

This phase is the longest and often spans several sessions. Commit after
each topic, so a later session continues from the documents.

## Steps

1. **Topics.** List the topics that need a decision before work can be
   planned: from the charter's components and principles, from what the
   repository already contains, and from the developer. Order them so that a
   topic comes after the ones it depends on. Agree the list with the
   developer, and keep it to what the first milestone needs; later topics
   can be decided when their prerequisites exist.
2. **For each topic:**
   - state the requirement and what it constrains;
   - lay out the options with their trade-offs, and give a recommendation
     with its reason;
   - let the developer decide. Record the decision with its rationale and
     the alternatives considered, and the date;
   - what the developer has not decided stays under "Proposed" or "Open
     questions". A proposal is never written into the agreed table.
3. **Where documents go.** A repository-wide topic goes at the documentation
   root. A component's topic goes in the folder that mirrors the component's
   source folder.
4. **Status line.** `Proposed` while nothing in it is agreed; `Agreed on
   <date>` once the developer agreed its decisions.
5. **Existing decision documents** are read, not rewritten. Give one the
   status, date, and scope lines if it lacks them, after asking.
6. Add each document to the index. Add the documents that state boundary
   rules to `documents.reviewAgainst` in the config, so the reviewer reads
   them.

## Confirmation

Show the list of decision documents with each one's status and what remains
proposed or open. Ask the developer to confirm that this is the set of
decisions to plan from.
