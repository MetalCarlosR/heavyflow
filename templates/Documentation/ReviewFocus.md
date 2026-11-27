# Review focus

<!-- heavyflow: guidance for the project-bootstrap skill, phase 6. Optional.
Write it when the project has rules that matter in review and that no script
can check. Take each rule from an agreed decision and link it; do not invent
rules here. Keep it to one page: the reviewer reads it on every review. Set
documents.reviewFocus in the config to this file. Delete every comment like
this one. -->

**Status:** Current guide, created <YYYY-MM-DD>.
**Scope:** The project rules that the reviewer agent checks on every branch
and that no scripted check covers. Each rule comes from an agreed decision,
linked beside it; this page is a reading aid, not a place where rules are
decided.

## Boundaries

- <A rule a change either follows or breaks, for example: "Domain-specific
  logic stays out of the core library." Source: [<Decision>](<Document>.md).>
- <For example: "A third-party library is used only inside its wrapper
  module." Source: [<Decision>](<Document>.md).>

## Documentation and tracking

- <For example: "A change to a public interface updates its guide in the same
  pull request.">

## Conventions

- <A convention that reviews often miss, with a link to the
  [conventions](Conventions.md).>

## Correctness

- <A class of mistake that matters here, such as a threading or lifetime rule
  from an agreed decision.>
