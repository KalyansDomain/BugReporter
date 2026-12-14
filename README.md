# Bug Reporter

A single-page bug tracker for QA and developers. QA files bugs under a module with severity, steps, expected/actual
and screenshots. Developers move each bug through **New → In progress → Ready to retest → Closed** (or Reopened / Not
a bug), and every bug has a notes timeline.

**Live page:** https://kalyansdomain.github.io/BugReporter/ (GitHub Pages, served from `index.html` on `main`).
It works on any phone or PC. Testers sign in with the email and password the project owner gives them.

## Where the data lives

The page itself is static. Bugs, history and screenshots are stored in a **Supabase** project (`bug-reporter`,
region ap-south-1). Supabase provides hosted PostgreSQL, logins and file storage.

| What | Where |
|---|---|
| Projects (name, ID prefix, modules, header links) | table `projects` |
| Who may use a project, and their role | table `members` (`tester` or `admin`) |
| Bugs, with a `log` history per bug | table `bugs` |
| Screenshots | private storage bucket `shots`, path `<project>/<file>` |

`supabase/schema.sql` creates all of it and is safe to re-run.

### Rules (enforced in the database, not only in the page)

- Only members of a project can see its bugs, project set-up and screenshots. Anonymous visitors see nothing.
- Public sign-up is off. Logins are created by the owner with `supabase/admin.sh`.
- Any member can report bugs, add notes and change status. Only the reporter or an admin can edit a report.
  Only admins can delete bugs or change the project set-up.
- Bug numbers, reporter, times and history entries are set by the database. A browser cannot fake who did
  something or when, and it cannot remove earlier history.
- The key inside the page is Supabase's *publishable* key. It is meant to be public and can only do what the
  rules above allow. The secret key never goes in the page or the repo; the owner keeps it in the macOS Keychain.

## Several projects

One database serves many projects. Open the page with `?p=<project-id>`, for example
`https://kalyansdomain.github.io/BugReporter/?p=alokozay`. Without `?p=`, it opens `alokozay`.

To add a project, insert a row into `projects` (id, name, prefix, modules, links), then add its members.

## Owner tools (`supabase/`)

| Script | Use |
|---|---|
| `admin.sh add <project> <email> [tester\|admin]` | Create a login (prints a first password once) and add it to a project |
| `admin.sh remove <project> <email>` | Remove someone from a project |
| `bugs.sh list [project]` | Open bugs, most severe first |
| `bugs.sh show <project> <no>` | One bug with its full history |
| `bugs.sh status <project> <no> <status> "<note>" [fixed_in]` | Developer status update (e.g. `retest` with the fix build) |
| `bugs.sh note <project> <no> "<note>"` | Add a note |

They need the Supabase CLI login (`npx supabase login`, run in a normal Terminal) and the project's secret key in
the Keychain (service `supabase-bugreporter-secret`).

## Bugs saved before the shared storage existed

Earlier versions of this page saved bugs only in the tester's browser. When a tester signs in on the same browser,
the page offers **"Send N to the shared tracker"**. That moves those bugs, with their screenshots and notes, into
the shared list once.

## Standalone mode

If the page cannot reach Supabase (for example, opened from a file with no network), it falls back to saving in
that browser only, and shows a red "Not shared" warning.

## Build

`src/bugreporter.html` is the source. `build.sh` wraps it into `index.html` (the page GitHub Pages serves).
Run `./build.sh` after changing the source, then commit both files.
