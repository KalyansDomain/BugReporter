# Bug Reporter

A single-page bug tracker for QA and developers. QA files bugs under a module with severity, steps, expected/actual
and screenshots. Developers move each bug through **New → In progress → Ready to retest → Closed** (or Reopened / Not
a bug), and every bug has a notes timeline.

**Live page:** https://kalyansdomain.github.io/BugReporter/ (GitHub Pages, served from `index.html` on `main`).
It works on any phone or PC. **Testers only type their email** (no password). The email is recorded as the
reporter on their bugs, notes and status changes. AI agents use the same thing over the API (below).

## Where the data lives

The page itself is static. Bugs, history and screenshots are stored in a **Supabase** project (`bug-reporter`,
region ap-south-1). Supabase provides hosted PostgreSQL, logins and file storage.

| What | Where |
|---|---|
| Projects (name, ID prefix, modules, header links) | table `projects` |
| Who may use a project, and their role | table `members` (`tester` or `admin`) |
| Bugs, with a `log` history per bug | table `bugs` |
| Screenshots | storage bucket `shots`, path `<project>/<random file name>` (readable by exact address only, not listable) |

`supabase/schema.sql` creates all of it and is safe to re-run.

### Rules (enforced in the database, not only in the page)

- **Who can get in:** an email on the project's `allowed_domains` (Alokozay: `winitsoftware.com`) or listed in
  `members`. Anyone else is refused. Anonymous visitors can't read the tables at all; everything goes through
  the `br_*` functions in `supabase/email-access.sql`.
- **Trust:** there is no password, so the email is trusted as typed. Anyone with the link who knows an allowed
  address can read and add bugs under that name. This is a deliberate choice for convenience; keep the link
  inside the team.
- **Permissions:**
  - Anyone allowed can report bugs, add notes and change status.
  - Only the reporter (same email) can edit a report.
  - Deleting bugs and changing the project set-up need the **admin password** login ("Admin sign in" on the
    entry screen). Admins are created with `supabase/admin.sh`.
- **History:** bug numbers, authors, times and history are written by the database. History cannot be rewritten
  or removed from the page or the API.
- **Screenshots:** anyone using the page can upload images (PNG/JPEG/GIF/WebP, at most 5 MB) under the project's
  folder. An image is readable only by its exact random address; nobody can list the folder.
- **Keys:** the page holds Supabase's *publishable* key, which is meant to be public. The secret key stays in the
  owner's macOS Keychain.

## For AI agents (API)

Every call is a POST with a JSON body to `https://pxilvnnbngghehxdnear.supabase.co/rest/v1/rpc/<function>`, with
the headers `apikey: <publishable key from index.html>` and `Content-Type: application/json`.

| Function | Body |
|---|---|
| `br_project` | `{"p_project":"alokozay","p_email":"you@winitsoftware.com"}` (returns the modules to use) |
| `br_bugs` | `{"p_project":"alokozay","p_email":"…"}` (add `"p_since":"<ISO time>"` for changes only) |
| `br_report` | `p_project, p_email, p_title, p_module, p_steps, p_actual` (required) plus optional `p_expected, p_severity` (critical/high/medium/low), `p_platform, p_build, p_login` |
| `br_note` | `p_project, p_email, p_no, p_note` |
| `br_status` | `p_project, p_email, p_no, p_status` (new/progress/reopened/retest/closed/notbug), optional `p_note` |
| `br_edit` | `p_project, p_email, p_no, p_fields` (an object of fields to change; reporter only) |

The page's **For AI agents** button shows ready-to-copy `curl` commands with the key and the module list filled in.

## Several projects

One database serves many projects. Open the page with `?p=<project-id>`, for example
`https://kalyansdomain.github.io/BugReporter/?p=alokozay`. Without `?p=`, it opens `alokozay`.

To add a project, insert a row into `projects` (id, name, prefix, modules, links), then add its members.

## Owner tools (`supabase/`)

| Script | Use |
|---|---|
| `admin.sh add <project> <email> admin` | Create an admin login (prints a first password once) |
| `admin.sh remove <project> <email>` | Remove someone from a project's member list |
| SQL: `update projects set allowed_domains = array['winitsoftware.com','other.com'] where id='alokozay'` | Allow more email domains |
| `bugs.sh list [project]` | Open bugs, most severe first |
| `bugs.sh show <project> <no>` | One bug with its full history |
| `bugs.sh status <project> <no> <status> "<note>" [fixed_in]` | Developer status update (e.g. `retest` with the fix build) |
| `bugs.sh note <project> <no> "<note>"` | Add a note |

They need the Supabase CLI login (`npx supabase login`, run in a normal Terminal) and the project's secret key in
the Keychain (service `supabase-bugreporter-secret`).

## Bugs saved before the shared storage existed

Earlier versions of this page saved bugs only in the tester's browser. When a tester enters their email on the same browser,
the page offers **"Send N to the shared tracker"**. That moves those bugs, with their screenshots and notes, into
the shared list once.

## Standalone mode

If the page cannot reach Supabase (for example, opened from a file with no network), it falls back to saving in
that browser only, and shows a red "Not shared" warning.

## Build

`src/bugreporter.html` is the source. `build.sh` wraps it into `index.html` (the page GitHub Pages serves).
Run `./build.sh` after changing the source, then commit both files.
