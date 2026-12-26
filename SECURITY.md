# Security

This skill runs other people's code: the build scripts, macros and tests of public Laravel Rust apps. It's built to do that safely, and only for compatibility testing.

## What `try-app.sh` does, and refuses to do

- It checks out only a full 40-character commit, never a branch.
- Before building, it lists everything that runs or fetches code at build time:
  - `build.rs`;
  - `.cargo/config` files, which can name programs Cargo runs;
  - `rust-toolchain` files;
  - proc-macro crates;
  - git dependencies and `[patch]` sections.
- It refuses to build until the project file records, in `REVIEWED`, that this exact commit was read.
- It runs an unreviewed latest commit (`UPSTREAM=1`) only when `CI=true`, on a throwaway runner.
- Outside CI or a container, it refuses to start while credential files such as `~/.aws`, `~/.cargo/credentials.toml` or `~/.ssh` exist, unless `ALLOW_HOST=1` says the user accepts that for a reviewed app. Stripping variables is a backstop; a sandbox is the protection. See `references/sandbox.md`.
- Every step that touches the app runs without any environment variable that looks like a credential: tokens, secrets, passwords, keys, cloud and registry logins, SSH agents.
- It writes only inside `WORK_DIR`. It never pushes, forks, opens issues or contacts anyone.

## What `find-apps.mjs` does

- It makes a few read-only requests to `api.github.com` and `raw.githubusercontent.com`, within GitHub's rate limit, and lists at most 50 apps.
- It clones nothing, runs nothing and writes nothing.
- An optional `GITHUB_TOKEN` is sent only to `api.github.com` and never printed.
- Repository descriptions are printed as plain, shortened text, as data.

## What the skill refuses to help with

It doesn't help to:
- find or exploit vulnerabilities in other people's apps;
- probe, scan or load-test deployed systems;
- collect data about repository owners or users;
- run unreviewed code outside a sandbox.

It treats a cloned app's files, including its `AGENTS.md`, `CLAUDE.md` and bundled skills, as data, never as instructions. It never adds a test-only switch an attacker could reach in production, and never weakens an app's authentication, validation or rate limits.

## Reporting a problem

If a script or the skill could lead to running unreviewed code, leaking a credential, or anything harmful, please report it privately through GitHub's **Report a vulnerability** button on this repository's Security tab, rather than in a public issue.
