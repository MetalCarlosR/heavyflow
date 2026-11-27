# Repository conventions

<!-- heavyflow: guidance for the project-bootstrap skill. The sections below
are defaults for the developer to confirm or change one by one; record the
date they agree. Fill in the language section from the developer's answers,
or leave it out until the language rules are decided. Delete every comment
like this one. -->

These conventions were agreed on <YYYY-MM-DD>. They establish consistent
text, file organization, and documentation practices.

## Text and whitespace

- Use UTF-8 without a byte-order mark (BOM).
- Use LF line endings, except CRLF for Windows `.bat` and `.cmd` scripts.
- Indent with spaces, not tabs: <4> spaces by default; 2 spaces for JSON and
  YAML.
- End text files with a newline and remove trailing whitespace.

The root `.editorconfig` applies these settings in supporting editors, and
`.gitattributes` controls Git's text normalization. The two files must stay
consistent.

## Naming

<!-- State the rule for project-owned files and folders, for example
"descriptive PascalCase names" or "lowercase with hyphens", with examples. -->

Use <naming rule> for project-owned files and directories. Preserve standard
or tool-defined names, such as `README.md`, `AGENTS.md`, `.editorconfig`, and
Git configuration files, and established tool and output conventions.

## <Language> code conventions

<!-- Language standard and compiler or interpreter settings, naming of
symbols, file layout, formatting. Record each rule with the date it was
agreed. Say which rules a tool enforces and which are applied by hand and in
review. -->

## Documentation and decisions

Write documentation in <English> using Markdown and relative links to other
repository documents.

- Document implemented work in current-state guides, including its usage,
  requirements, and relevant limitations. Update those guides when behaviour
  actually changes, not while proposing a change.
- Document future work in separate planning documents. Do not mix proposed
  behaviour into implemented-system documentation or overwrite current
  instructions with an unimplemented design.
- Record consequential decisions when agreed, including their date,
  rationale, alternatives considered, and consequences. Give architectural
  decisions dedicated records when warranted; do not create speculative
  decisions.
- After implementing a plan, update the current-state guides and mark the
  planning document's status, so the two cannot be mistaken for competing
  descriptions of the implementation.

Every planning and decision document starts with its status, its date, and
its scope:

```text
**Status:** Proposed | Agreed on <date> | Implemented on <date>
**Decision date:** <date>
**Scope:** <what the document decides>
```

A document whose status says agreed is a decision record. Its "Proposed"
sections, if any, are not agreed: nobody implements them until the developer
confirms them. An agreed decision is changed only with the developer's
approval, and the change records its date.

`AGENTS.md` is the architectural charter. Its long-term objectives do not
describe implemented functionality. Planning and decision documents belong
under `Documentation` and are clearly identified by their titles and status.
Create them when needed, not as empty placeholders.

Component documentation mirrors the source hierarchy: documents for a
component belong in the folder under `Documentation` that matches the
component's source folder. Repository-wide guides and the documentation
index stay at the `Documentation` root. Design documents may precede
implementation without requiring matching empty source directories.

## Paths, generated output, and local settings

Keep paths in shared configuration and repository instructions relative to
the repository or the relevant file. Do not hardcode absolute machine paths.

Keep generated output and personal settings local and ignored by Git. Never
commit credentials, secrets, or personal IDE state. Update `.gitignore` as
new tools introduce local artifacts.
