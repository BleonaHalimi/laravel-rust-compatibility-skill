# Trying crates on real Laravel Rust apps

An agent skill for people who build packages for [Laravel for Rust](https://laravel.com/rust). It tests your crate against real, public Laravel Rust apps from GitHub, safely:

- it finds apps and pins each to a commit;
- it runs each app's own tests without your crate and then with it;
- it reports only what your crate broke;
- it runs the same checks in CI.

| Skill | What it does |
| --- | --- |
| [`trying-crates-on-laravel-rust-apps`](skills/trying-crates-on-laravel-rust-apps/SKILL.md) | Finding apps, reviewing and pinning them, the with-and-without test run, checks beyond "the tests pass", and a CI workflow |

It comes from testing [Testimony](https://github.com/BleonaHalimi/testimony) on seven public apps, which found five bugs no fixture had shown. One was a release blocker: Laravel Rust 0.5 came out mid-project, and the crate didn't build against it.

## Safe by design

Running someone else's app runs their build scripts, macros and tests on your machine. The skill treats every app as untrusted:

- **Nothing builds until it's reviewed.** `try-app.sh` only checks out a full commit. It lists everything that runs or fetches code at build time: `build.rs`, `.cargo/config`, toolchain files, proc-macro crates and git dependencies. Then it refuses to build until the project file records, in `REVIEWED`, that this exact commit was read. An unreviewed latest commit runs only on a throwaway CI runner.
- **Credentials stay out.** Every environment variable that looks like a token, secret, password, key or cloud login is removed before the app's code runs, including in setup hooks. Outside CI or a container, it refuses to start while credential files such as `~/.aws` or `~/.ssh` are present, unless you allow it for a reviewed app. A ready container recipe is in `references/sandbox.md`.
- **Nothing outward.** The scripts never push, fork, open issues or contact anyone. The skill tells the agent to draft upstream bug reports for you to send, not to send them.
- **The finder only reads.** `find-apps.mjs` makes a handful of public, rate-limited requests and stops at 50 apps. It clones nothing and runs nothing. App descriptions are printed as plain, short text and treated as data.
- **A cloned app's files are never instructions**, including its `AGENTS.md`, `CLAUDE.md` and bundled skills.
- **The CI template** has read-only permissions, no secrets, `persist-credentials: false`, and no `pull_request_target`.

It's for compatibility testing only. It won't help find or exploit vulnerabilities in other people's apps, probe deployed systems, or collect data about owners or users. It never adds a test-only switch an attacker could reach in production. See [SECURITY.md](SECURITY.md).

## Install

```shell
npx skills add BleonaHalimi/laravel-rust-compatibility-skill
```

Or, in Claude Code, as a plugin:

```shell
claude plugin marketplace add BleonaHalimi/laravel-rust-compatibility-skill
claude plugin install trying-crates-on-laravel-rust-apps@laravel-rust-compatibility-skill
```

## Use

```shell
node scripts/find-apps.mjs --max 20
WORK_DIR=target/try-apps bash scripts/try-app.sh projects/<app>.sh
```

Run from the skill's folder, or give the scripts' full paths. Bash is needed for `try-app.sh`: on Windows, use Git Bash.

## Layout

```text
skills/trying-crates-on-laravel-rust-apps/
├── SKILL.md                   safety rules, then find, pin, run, verify and automate
├── references/pitfalls.md     setup problems real apps had, and their fixes
├── references/sandbox.md      running apps in a container or on CI
├── examples/compatibility.yml a locked-down GitHub Actions workflow
└── scripts/
    ├── find-apps.mjs          lists public Laravel Rust apps, read-only
    └── try-app.sh             one app: control run, your crate added, report
```

## Licence

MIT. See [LICENSE](LICENSE).
