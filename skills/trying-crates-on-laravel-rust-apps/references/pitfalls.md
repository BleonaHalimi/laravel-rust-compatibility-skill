# Pitfalls seen on real Laravel for Rust apps

Each of these came up while trying a crate on seven public apps, on Laravel Rust 0.4 and 0.5. They're grouped by the step where they show up.

## Getting the app to run

| Problem | Seen as | Fix in the project file |
| --- | --- | --- |
| No `.env` | The app panics at boot, or every test fails the same way. | `setup() { cp .env.example .env; }` |
| A storage folder the app expects is missing | Upload or export tests fail with "No such file or directory". | `mkdir -p storage/app` in `setup` |
| Tests need PostgreSQL | The official starter's tests need Postgres. | Point the app at SQLite in `setup`, if its config allows. Otherwise start a throwaway server. Never use a real one. |
| Tests need MySQL | `Access denied` or `Unknown database`. | A throwaway server, such as the CI runner's MySQL, started for that job only, or a local one on its own port with its data in a temporary folder. Have `setup` create the database. |
| A test file that only builds on Unix | One test file uses Unix file permissions, so on Windows *no* test compiles. | On Windows only, remove that file in `setup`. Say why in a comment. |
| Compiling runs out of memory | An app with 81 test binaries ran out of memory on an 8 GB machine. | `TEST_COMMAND="cargo test -j 2"` |
| Some tests fail anyway | Time zones, missing services, the platform. | Nothing: the control run catches them. Report how many failed without the crate. |

## Adding your crate

| Problem | Seen as | Fix |
| --- | --- | --- |
| Two copies of `laravel-rust` | A new Laravel Rust release came out, and the starter moved to it. The crate required the older one, so the app built both, and the crate's provider didn't compile against the app's `Application`. | Widen the crate's requirement, such as `laravel-rust = ">=0.4, <0.6"`, if nothing it uses changed. Test each minor version in CI. `try-app.sh` warns when `cargo tree -d -i laravel-rust` shows two copies. |
| Wiring in on an unusual `src/app.rs` | Apps chain `Application::configure()` differently. | In `integrate`, edit after the first `Application::configure()`, and fail clearly if it isn't there. |
| `cargo add --path` on Windows | A `/c/...` path isn't understood by Cargo. | Pass a native path: `cygpath -m` in Git Bash, which `try-app.sh` does. |

## What the crate found

These were bugs in the crate under test, only visible on real apps:

- **Values that change on every run:**
  - fractions of a second trimmed of trailing zeros;
  - ULIDs from the framework's own `Ulid` type;
  - keys inside longer strings, such as `event-01J…`;
  - signed URLs' `expires`;
  - rate-limit headers that depend on test order.
- **Values that must never be shown:** webhook signatures in headers with `signature` in the name, refresh tokens, and API keys.
- **Shapes no fixture had:** responses with integer map keys, which broke a serde round trip; a route layout with no API routes at all, so nothing was recorded and nothing said why.

The lesson each time: give the crate's own tests the case the app showed, then fix it.

## Automating it

| Problem | Fix |
| --- | --- |
| An upstream change fails CI for reasons unrelated to the crate | Pin commits for the required job. Try each app's latest commit only in a weekly job allowed to fail. |
| Editing the harness while it runs | Bash reads a script as it goes, so an edit mid-run ends it with a syntax error near the end. Don't edit `try-app.sh` while it's running. |
| Slow first runs | Cache `target/` for each app's folder, such as with `Swatinem/rust-cache` and one `workspaces` entry per app. Keep the clone's `target/` between runs: `try-app.sh` cleans everything else. |
