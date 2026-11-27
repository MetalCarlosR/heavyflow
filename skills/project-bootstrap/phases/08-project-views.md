# Phase 8: Project views

Goal: the GitHub Project has a table view, a board view, and a roadmap view.

GitHub has no API or command for creating Project views. They are created in
the browser, on the Project's page, by someone signed in to GitHub. That is
the developer; never sign in for them, and never type or read a password,
token, or code.

## The views

| View | Layout | Set up as |
| --- | --- | --- |
| **Table** | Table | Columns: Title, Status, System, Tracker ID, Milestone, Assignees, Start date, Target date. This is the view for filtering by System or Tracker ID. |
| **Board** | Board | Columns by the Status field: Todo, In progress, Decision needed, Done. This is the view for current work. |
| **Roadmap** | Roadmap | Start date and Target date as the date fields, with markers for milestones. Items without dates appear without a bar; `/heavyflow:plan-dates` sets the dates. |

The Project's page is `https://github.com/users/<owner>/projects/<number>`
for a user, and `https://github.com/orgs/<owner>/projects/<number>` for an
organization.

## Steps

1. Ask the developer how they want this done:
   - **By the agent, in a browser where the developer is signed in.** Only
     if this session has a browser tool. Open the Project's page. If a
     sign-in page appears, stop and ask the developer to sign in there, then
     continue when they say it is done. Create the three views through the
     page: add a view, choose its layout, name it, and set its fields as in
     the table above. Change nothing else on the page.
   - **By the developer.** Give them the Project's URL and the table above.
2. Read the views back, to check them. For a Project owned by a user:

   ```text
   gh api graphql -f query='query($owner: String!, $number: Int!) { user(login: $owner) { projectV2(number: $number) { views(first: 20) { nodes { name layout } } } } }' -f owner=<owner> -F number=<number>
   ```

   For an organization, the query starts with `organization(login: $owner)`
   instead. The layouts are `TABLE_LAYOUT`, `BOARD_LAYOUT`, and
   `ROADMAP_LAYOUT`. If the query fails, say so, and ask the developer to
   confirm the views by looking.
3. Name the views in the project tracker's "Where status lives" section, if
   their names differ from Table, Board, and Roadmap.

## Confirmation

Show the views that exist, as read back or as the developer reports them,
and ask the developer to confirm.
