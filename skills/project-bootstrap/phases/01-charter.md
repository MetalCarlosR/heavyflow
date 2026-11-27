# Phase 1: charter

Goal: a charter, `AGENTS.md`, that says what the project is, its principles,
and the rules for AI agents, and a `CLAUDE.md` that includes it.

The template is `<plugin>/templates/AGENTS.md`.

## Steps

1. **Existing material.** If the project has an `AGENTS.md`, a `CLAUDE.md`
   with content, or a README that states goals or rules, read it and ask the
   developer whether the charter keeps it, adapts it, or replaces it.
2. **Interview.** Go through the sections with the developer, one topic at a
   time. Propose wording from what the repository shows and what they said
   before, and let them correct it:
   - name, type, languages and tools, platform;
   - the vision: what the project is, who it is for, what it must remain;
   - the objectives, and which are long-term;
   - the components, and what each must not depend on;
   - the architectural principles. Ask directly for boundaries: what must
     never depend on what, and what must stay out of which component. The
     reviewer agent enforces what is written here, so each principle must be
     a rule a change either follows or breaks;
   - the initial scope and the non-goals;
   - the current status: what exists today.
3. **Write `AGENTS.md`** from the template. Section 6, the instructions for
   AI agents, stays as it is, with the document paths changed if the project
   uses other ones. Leave out a section the developer has nothing for yet,
   rather than inventing content.
4. **Write `CLAUDE.md`** with the single line `@AGENTS.md`. If a `CLAUDE.md`
   with content exists, keep its content and add that line, after asking.
5. Set `documents.charter` in the config if the charter is not `AGENTS.md`.

## Confirmation

Show the charter and ask the developer to confirm its text.
