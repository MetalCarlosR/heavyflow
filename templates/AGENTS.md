# <Project name> - Project Scope and Agent Instructions

<!-- heavyflow: guidance for the project-bootstrap skill. Fill each section
from the developer's answers and delete every comment like this one. Keep
section 6 as it is, apart from the document paths if the project uses other
ones. Write what the developer decided, not what seems likely. -->

## 1. Project overview

**Project name:** <Project name>
**Project type:** <What kind of software this is>
**Primary language and tools:** <Languages, frameworks, build system>
**Primary development platform:** <Platform>

### Vision

<!-- Two or three paragraphs: what the project is, who it is for, and what it
must remain or must never become. -->

---

## 2. Primary objectives

<!-- One subsection per objective: what must be true for the project to
succeed. Say which objectives are long-term and which are needed now. -->

### 2.1 <Objective>

---

## 3. Major components

<!-- One subsection per component: what it is, what it provides, and what it
must not depend on. -->

### 3.1 <Component>

---

## 4. Architectural principles

<!-- The rules that hold everywhere, each a short named principle: separation
of responsibilities, the direction of dependencies, what must stay out of
which component, testability, ownership and lifetime, external dependencies.
The reviewer agent enforces these under "Boundaries", so state them as rules
that a change either follows or breaks. -->

### <Principle>

---

## 5. Development methodology

<Project name> is developed incrementally through planned milestones.

**Do not attempt to implement everything at once.**

For each significant feature or subsystem:

1. Understand the requirements.
2. Evaluate architectural implications.
3. Identify dependencies and integration points.
4. Propose an implementation plan.
5. Discuss relevant alternatives and trade-offs.
6. Implement the agreed scope.
7. Build and validate the implementation.
8. Add appropriate tests and documentation.

Prefer small, verifiable changes over large speculative implementations.

Architectural decisions are documented, including their rationale and
consequences.

---

## 6. Instructions for AI agents

When working in this repository, follow these rules. They apply to every AI
coding agent. Claude Code reads this file through `CLAUDE.md`.

### Starting a new session

Read this charter, then `Documentation/README.md`,
`Documentation/Conventions.md`, and `Documentation/DevelopmentSetup.md`
before proposing changes. Inspect the current repository state and any
planning or decision documents relevant to the requested work.

Do not assume access to earlier conversations. Use repository documents as
the shared context, distinguish agreed decisions from proposals, and ask
about missing decisions rather than inventing them. Keep implemented-state
documentation separate from future planning, as the conventions define.

Follow `Documentation/TeamWorkflow.md` for branches, commit messages, pull
requests, and claiming work.

Planned work is tracked as GitHub issues in the project's GitHub Project.
`Documentation/ImplementationTracker.md` is the roadmap that links each item
to its issue, and `Documentation/ProjectTracker.md` summarizes it. Issue
assignees and Project statuses show what is claimed and in progress.

In Claude Code, the heavyflow plugin provides `/heavyflow:task-start <ID>`,
`/heavyflow:task-finish`, and `/heavyflow:task-merge` to claim, finish, and
merge a tracker item, and the `heavyflow:reviewer` agent to review a branch.
`Documentation/AgentTooling.md` describes them. The project facts these
tools need are in `.claude/heavyflow.json`.

### Orchestrator sessions

A session started as the project's orchestrator, which plans work and
launches sub-sessions for individual tasks, runs `/heavyflow:orchestrate`
and reads `Documentation/OrchestratorGuide.md` before doing anything else.

### Understand before implementing

Inspect the relevant source code, existing documentation, and architectural
boundaries before proposing changes.

Do not assume that a system exists or behaves in a particular way without
verifying it.

### Plan before major changes

For substantial architectural work, present a clear implementation proposal
before modifying code.

Explain dependencies, alternatives, risks, and expected results.

Do not independently introduce major architectural decisions without
approval.

### Avoid overengineering

Implement the requirements of the current milestone.

Do not introduce unnecessary abstraction layers, speculative extensibility,
or unrelated functionality.

### Preserve the architecture

Do not create a dependency that the architectural principles forbid, and do
not move responsibility across the boundaries they draw.

### Prefer correctness over shortcuts

Do not introduce temporary hacks that undermine architectural boundaries.

When a temporary solution is necessary, document its limitations and
intended replacement.

### Validate changes

Build and test affected parts whenever the environment permits.

Do not claim that code has been compiled, tested, or verified unless those
actions were actually performed.

### Maintain documentation

Update relevant documentation when architectural decisions, public
interfaces, build procedures, or important behaviours change.

Keep documentation consistent with the implementation.

Organize component documentation under `Documentation` by mirroring the
repository's component folders. Keep repository-wide guides, conventions,
and the documentation index at the `Documentation` root. Component plans,
current-state guides, and decision records follow the mirrored hierarchy
while remaining separate documents with a clear status. Create folders when
needed for actual documents, not as empty placeholders.

### Communicate uncertainty

Clearly distinguish verified behaviour, assumptions, recommendations, and
unresolved decisions.

Ask for clarification when an important requirement is ambiguous.

---

## 7. Initial scope and non-goals

<!-- What the first milestones focus on, and a list of what is explicitly
not an immediate goal. -->

---

## 8. Long-term vision

<!-- A short statement of what the project should become, and the qualities
that define it. -->

---

## 9. Current project status

**Status:** <What exists today, in two or three sentences. Update it when a
task changes it.>

No architecture should be considered final solely because it is mentioned in
this document. Specific decisions, interfaces, and milestones are discussed
and documented incrementally.

**Agent instruction:** Treat this document as the project's architectural
charter. Do not interpret the long-term objectives as authorization to
implement them immediately.
