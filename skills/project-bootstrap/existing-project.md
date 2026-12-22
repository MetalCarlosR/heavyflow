# Setting up a project that already exists

Read by the `project-bootstrap` skill when the repository already has code
or documentation: in phase 0 to understand the project, and at the start of
every later phase for the rules that differ from a new project.

A new project decides first and builds afterwards. An existing project has
already built, so the setup's job is to write down what is there, find what
is undecided or unfinished, and plan from that. It does not redo what the
project already has.

## Understanding the project (phase 0)

The later phases propose a charter, conventions, decisions, and tracker
items. Their proposals are only as good as what this step learns, so do it
before asking the developer anything about the project's content.

### 1. Read what is cheap

The status script's `survey` gives the size and shape of the repository.
Read, in this order:

1. The documentation it lists, in full when `documentation.estimatedTokens`
   is small next to this session's context; otherwise the README, the
   charter-like files, and the documents about architecture and building,
   and say which were not read.
2. The files in `survey.manifests`: they name the tools, the dependencies,
   and the build and test commands.
3. The last thirty commit subjects, `git log --oneline -30`, and the
   branches, `git branch --all --list`, for what was worked on recently and
   what is still open.

Do not read the source code yet.

### 2. Judge the documentation

From what was read, can you say what the project is for, what its
components are and how they depend on each other, how it is built and
tested, and what is planned? Tell the developer in a few lines what the
documentation answers and what it leaves open.

### 3. Fill the gaps, the developer's choice

If the documentation leaves the project unexplained, the rest has to come
from the code or from the developer. Put the choice to them, with the cost
of each:

| Choice | What happens | Cost |
| --- | --- | --- |
| **Read the code** | The source is read in full and summarized. | About `survey.code.estimatedTokens` tokens of reading, a rough figure, plus the summaries. State the figure and the number of files before asking. |
| **The developer explains** | They describe the project in their own words; you ask about what is still unclear. | Their time. Nothing is verified against the code. |
| **Both** | They explain first; you then read only the parts their explanation points to or leaves unclear. | Between the two. Usually the best result for a large repository. |

Do not start a full read without their yes to it.

When the developer explains, ask for: what the project does and for whom;
its components and what each must not depend on; how to build and test it;
what is finished, what is half-built, and what is planned; and decisions
they consider settled.

When the code is read:

- Where the environment has sub-agents, give the reading to read-only
  sub-agents, one per top-level component in `survey.folders`, so the
  source does not fill this session's context. Each returns a summary of
  one component: its purpose, its public surface, what it uses from other
  components, how it is built and tested, the conventions its code follows,
  and what looks unfinished, each with the path where it shows. A
  multi-agent workflow needs the developer's explicit opt-in; plain
  sub-agents do not.
- Where there are none, read component by component and write each summary
  down before reading the next.
- Skip generated code, third-party code kept in the repository, and data
  files, and say what was skipped.

### 4. Write the survey

Write the survey from `<plugin>/templates/Documentation/ProjectSurvey.md`
into the project's documentation folder. If the project has no such folder
yet, ask the developer for its name first; the default is `Documentation`.
Phase 0 records the survey's path in the config as
`documents.projectSurvey`. Its "Sources" table says what was read and what the
developer said, so that nobody later takes an explanation for a verified
fact.

Show the survey to the developer and correct it with them. It is a record
of the setup: the later phases read it, and nothing keeps it current after
the setup.

## The gap report

For a project that exists, phase 0's phase plan is a gap report: for each
phase, what the project already has, what is missing, and what needs the
developer's decision. Build it from the status script's `setup` and the
survey:

| The phase's state | Meaning | Proposal |
| --- | --- | --- |
| `notStarted` | Nothing of it exists. | Write it new, from the survey. |
| `incomplete` | Pieces exist; `missing` names the rest. | Keep what exists, and add what is missing. |
| `unconfirmed` | The pieces exist, but the developer has not confirmed them for this workflow. | Go through them once with the developer; adapt only what the workflow needs. |
| `done` | Confirmed. | Nothing. |

The script sees whether a file exists, not whether its content is right.
Where the survey shows that an existing document is thin or out of date,
say so in the report.

## Rules for the later phases

| Phase | What differs for a project that exists |
| --- | --- |
| **1. Charter** | Propose every section from the survey, and let the developer correct it. "Current status" is what the code has today. Principles and boundaries are rules for new changes: where the existing code breaks one, record that in the charter's status, and make the repair an item in phase 5 if the developer wants it. |
| **2. Conventions** | Propose the conventions the code already follows. Where the code is not consistent, ask which form is the rule; the other places stay as they are until a task changes them. Take the build and test commands from the survey, and run them. |
| **3. Decisions** | Go through "Decisions the code already made" in the survey. For each, the developer answers: **confirmed** (recorded as agreed, with the note "as built" in its rationale), **to change** (recorded as built, with the change under "Proposed"; the change becomes an item in phase 5), or **leave undocumented**. Do not lay out options for something that is built and that the developer does not want to revisit. New decisions are needed only for work that is still to come. Write each answer into the survey's table. |
| **4. Decision review** | Decisions confirmed as built in phase 3 by the same developer get the quick pass. Documents that existed before the setup get the full pass. |
| **5. Roadmap and tracker** | Items come from: agreed decisions that are not implemented yet, changes to what was built, the survey's "Unfinished and planned work", and the existing issues. Finished work becomes a `Done` item only when an open item depends on it or the developer wants it on the roadmap; the tracker is a plan, not a history. For each existing open issue the developer decides: it becomes an item, an item covers it and they close it, or it stays outside the tracker. Write each outcome into the survey's "Existing issues" table. If the repository already has milestones on GitHub, ask whether they are the roadmap's milestones. |
| **6. Workflow and tooling** | Existing settings, hooks, and workflow files are merged into, never replaced. Existing pull request checks go into `merge.requiredChecks` by the names GitHub shows. Where the repository checks run is asked here too: other workflows on pull requests do not answer it. Ask how the team reviews and approves pull requests today, and record that in the team and approval settings rather than the defaults. |
| **7. GitHub, branch protection** | If the base branch already has a protection rule, show it and leave it as it is unless the developer asks for a change. |
| **7. GitHub** | Issues the survey marks "Becomes item `<ID>`" are adopted, not created again: see phase 7's step C. An existing Project is reused when its title is the one in the config. |
