# Phase 2: conventions and documentation base

Goal: the documentation index, the conventions, and the development setup
guide, with the build and test commands recorded in the config.

Templates: `<plugin>/templates/Documentation/README.md`, `Conventions.md`,
and `DevelopmentSetup.md`.

## Steps

1. **Conventions.** Go through the template's sections with the developer.
   Each rule is a default they confirm or change:
   - text and whitespace. If the project has no `.editorconfig` or
     `.gitattributes`, propose them to match what was agreed;
   - naming of files and folders;
   - the language rules: standard, compiler or interpreter settings, symbol
     naming, file layout, formatting. Record what is decided now and leave
     the rest out; an undecided rule is not written as if it were agreed;
   - documentation and decisions. This section is what the rest of the
     workflow relies on: current-state guides apart from plans, and a
     status, a date, and a scope at the top of every decision document;
   - paths, generated output, and local settings.
   Record the date the developer agrees.
2. **Development setup.** Fill the template from what the repository has and
   what the developer says: the tools with their versions, and the build and
   test commands. Run each command if the environment allows, and say in the
   guide which ones were verified.
3. **Validation commands.** Put the commands that build and test the project
   into `validation.commands` of the config, in the order they must run,
   each as `{ "name": "<short name>", "run": "<command>" }`.
   `/heavyflow:task-finish` runs exactly these. A project with nothing to
   build yet keeps the list empty.

   Each command is run by the tool its `shell` names: `powershell`, the
   default, or `bash`, the default for a command that starts a PowerShell
   script. Run each command once with that tool before recording it. If a
   command works in the PowerShell tool and fails in the Bash tool, the
   cause is usually Git's own `link.exe`, `find.exe`, or `sort.exe`, which
   come first on the Bash tool's PATH; that is why `powershell` is the
   default. A build script that calls such tools has the same problem under
   `bash`: give it `"shell": "powershell"`, which asks the developer each
   time the script starts, or list the commands it runs instead of the
   script.
4. **Index.** Write the documentation index, listing only documents that
   exist. Later phases add their documents to it.
5. Set `documents.readFirst` in the config to the charter, the index, the
   conventions, and the development setup guide, at their actual paths.

## Confirmation

Show the three documents and the validation commands, and ask the developer
to confirm the conventions.
