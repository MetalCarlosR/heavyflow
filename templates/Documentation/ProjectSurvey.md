# Project survey

<!-- heavyflow: guidance for the project-bootstrap skill, phase 0, for a
project that already had code or documentation. The survey records what the
project looked like when heavyflow was set up, so that later phases, which
may run in other sessions, start from it. Write only what was read or what
the developer said, and say which. Leave out a section that would be empty.
Delete every comment like this one. -->

**Status:** Record of the survey of <YYYY-MM-DD>, made when heavyflow was set
up. It is not updated afterwards, apart from the developer's answers in its
tables; the current-state guides describe the project as it is.
**Scope:** What the project is and has, what the code already decided, what
is unfinished, and what the developer still has to answer.

## Sources

| Source | What was used |
| --- | --- |
| **Documentation** | <The documents that were read, or "none exists".> |
| **Code** | <"Structural scan only", "read in full", or the parts that were read.> |
| **The developer** | <What they explained, in summary, or "nothing yet".> |

Not read: <what was left out, and why>.

## What the project is

<What it does, who uses it, and what state it is in. Two or three
paragraphs.>

## Components

| Component | Folder | Purpose | Depends on |
| --- | --- | --- | --- |
| **<Component>** | `<folder>` | <What it is for.> | <The components it uses.> |

## Build, test, and tools

<The tools with their versions, and the build and test commands found. Say
which commands were run and what they printed.>

## Conventions the code follows

<Naming, file layout, and formatting as the code shows them, and where the
code is not consistent.>

## Decisions the code already made

<!-- What the code already does that a new project would have had to decide:
structure, dependencies between components, data formats, libraries, error
handling. Phase 3 asks the developer about each row. -->

| Topic | As built | Where it shows | The developer's answer |
| --- | --- | --- | --- |
| **<Topic>** | <What the code does.> | `<path>` | <Not asked yet / Confirmed / To change / Leave undocumented> |

## Unfinished and planned work

<!-- Half-built features, TODO comments that describe real work, branches
and pull requests that are still open, and what the documentation promises
but the code lacks. Phase 5 turns these into tracker items with the
developer. -->

- <What is unfinished, and where it shows.>

## Existing issues

<!-- The open issues the repository had. Phase 5 fills in the outcome of
each with the developer; phase 7 adopts the ones that became items. -->

| Issue | Title | Outcome |
| --- | --- | --- |
| #<n> | <Title> | <Not decided yet / Becomes item <ID> / Covered by item <ID>; the developer closes it / Stays outside the tracker> |

## Open questions

- <What the survey could not find out, and which phase needs the answer.>
