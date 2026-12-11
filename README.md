# Bug Reporter

A single-page bug tracker for QA and developers. QA files bugs under a module with severity, steps, expected/actual and screenshots; developers move each bug through **New → In progress → Ready to retest → Closed** (or Reopened / Not a bug), with a notes timeline on every bug.

## Two ways to run it

| Mode | How | Storage |
|---|---|---|
| **Claude artifact (shared)** | Publish `src/bugreporter.html` as a Claude artifact with the capabilities below | Shared database: everyone with access sees one list live; Claude can read and update bugs |
| **Standalone** | Open `index.html` in a browser (or host it anywhere) | This browser only (localStorage) — for demos or a single tester |

The page detects which one it is in; no code changes needed.

### Artifact capabilities

```json
{
  "db": { "rules": [
    { "path": "",     "read": "view", "write": "interact" },
    { "path": "meta", "read": "view", "write": "admin" }
  ]},
  "user": { "scopes": ["profile"] },
  "assets": { "upload": "interact" },
  "downloads": true,
  "ui": { "claims": "all" }
}
```

- Contributors (QA) can report, edit their own reports, add notes and change status.
- Only Editors/Owner can change the project setup and delete bugs.
- Share with QA as **Contributor**. People outside your organization get read-only access unless invited by email as **Editor**.

## Set up for a new project

Open the page as the owner → **Project** button:

- **Project name** and **Bug ID prefix** (e.g. `ALK` → `ALK-001`)
- **Modules**, one per line as `Group: Module` (groups become headings, e.g. `Web portal: Sales Invoices`, `Mobile app: Collection`)
- **Header links**, one per line as `Label | https://…` (no passwords — everyone with access can read the page)

Or seed it directly: document `meta/project` = `{ name, prefix, modules: [{group, name}], links: [{label, url}] }`.

## Data model

`bugs/<id>`: `no, title, module, platform, severity (critical|high|medium|low), status (new|progress|reopened|retest|closed|notbug), steps, expected, actual, build, login, shots[], reporterId, createdAt, updatedAt, fixedIn?, log[] ({at, by, type: created|status|note|edit, from?, to?, text?})`

A developer (or Claude) updates a bug by setting `status`, `updatedAt` and appending to `log` (use `by: "claude"` for Claude's entries).

## Build

`./build.sh` regenerates `index.html` from `src/bugreporter.html`.
