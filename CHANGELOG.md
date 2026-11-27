# Changelog

Each release raises `version` in `.claude-plugin/plugin.json` and gets a Git
tag, which projects pin in their pull request workflow.

## 0.1.0 - unreleased

First version.

- Skills: `project-bootstrap`, `orchestrate`, `task-start`, `task-finish`,
  `task-merge`, and `tracker-sync`.
- The `reviewer` agent.
- Scripts that read a project's config, tracker items, and merge gate, and
  that set up a GitHub Project and its issues.
- Checks for documentation links, roadmap links, linked issues, and tracker
  integrity, with a GitHub action that runs them on pull requests.
- Templates for a project's documents, settings, protective hook, and pull
  request workflow.
