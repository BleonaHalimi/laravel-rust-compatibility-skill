#!/usr/bin/env bash
# Tries a crate you're building on one real Laravel for Rust app, pinned to a commit.
#
#   scripts/try-app.sh projects/<app>.sh
#
# It clones the app, runs the app's tests without your crate, adds your crate, and runs them
# again. It passes when no test that passed without your crate fails with it. A report goes to
# $WORK_DIR/<app>.md, with the log of each step in $WORK_DIR/<app>-logs.
#
# The app's code is someone else's: its build scripts, macros and tests run on this machine.
# So this script:
#
#   - only checks out a full 40-character commit, never a branch;
#   - refuses to build anything until the project file says that commit was reviewed
#     (REVIEWED set to the same commit), and lists what to review when it isn't;
#   - allows an unreviewed latest commit (UPSTREAM=1) only on a CI runner (CI=true), which is
#     thrown away after the job;
#   - runs every command that builds or runs the app's code without any environment variable
#     that looks like a credential (tokens, secrets, passwords, keys, cloud logins);
#   - outside CI or a container, refuses to start while credential files such as ~/.aws or
#     ~/.ssh exist, unless ALLOW_HOST=1 says you accept that;
#   - never pushes, forks, opens issues or contacts anyone.
#
# Run it in a disposable place, such as a CI runner with read-only permissions or a container,
# not on a machine that holds credentials you care about.
#
# A project file sets:
#
#   REPOSITORY    https URL of a public Git repository (required)
#   REVISION      the full commit to test (required unless UPSTREAM=1)
#   REVIEWED      the same commit, set once you've read what it runs at build time (required)
#   CRATE         the name of your crate, as `cargo add` takes it (required)
#   CRATE_PATH    the local path of your crate (required)
#   TEST_COMMAND  defaults to "cargo test"
#
# and may define these functions, which run inside the app's directory:
#
#   setup       prepare the app: copy .env.example, point it at SQLite, and so on
#   integrate   wire your crate in after `cargo add`, such as registering a provider
#   verify      your crate's own checks, after the tests ran with it; return non-zero to fail

set -euo pipefail

[[ $# -eq 1 && -f "$1" ]] || { sed -n '2,4p' "$0" >&2; exit 2; }

REPOSITORY="" REVISION="" REVIEWED="" CRATE="" CRATE_PATH="" TEST_COMMAND="cargo test"
NAME="$(basename "$1" .sh)"
unset -f setup integrate verify 2>/dev/null || true
# shellcheck source=/dev/null
source "$1"

work_root="${WORK_DIR:-$PWD/target/try-apps}"
[[ -n "$work_root" && "$work_root" != "/" ]] || { echo "error: WORK_DIR can't be empty or /" >&2; exit 2; }
work="$work_root/$NAME"
logs="$work_root/$NAME-logs"
report="$work_root/$NAME.md"

die() { printf 'error: %s\n' "$*" >&2; exit 2; }
[[ "$REPOSITORY" =~ ^https://[^[:space:]]+$ ]] || die "REPOSITORY must be an https URL"
[[ -n "$CRATE" && -d "$CRATE_PATH" ]] || die "CRATE and CRATE_PATH must name your crate and its folder"
# Absolute, because `cargo add` runs inside the app's folder.
CRATE_PATH="$(cd "$CRATE_PATH" && pwd)"
if [[ "${UPSTREAM:-0}" == 1 ]]; then
    [[ "${CI:-}" == true ]] || die "UPSTREAM=1 runs a commit nobody reviewed: only on a throwaway CI runner (CI=true)"
elif [[ ! "$REVISION" =~ ^[0-9a-f]{40}$ ]]; then
    die "REVISION must be a full 40-character commit, so the code you reviewed is the code that runs"
fi
[[ "$NAME" =~ ^[A-Za-z0-9._-]+$ ]] || die "the project file's name may only hold letters, digits, '.', '_' and '-'"

# A path a native program can read: Windows programs don't understand /c/... paths.
native() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else printf '%s\n' "$1"; fi; }

# Leaving variables out isn't a sandbox: the app's code can still read files in the home folder.
# Outside CI or a container, refuse to start while credential files are there, unless asked.
sandboxed=0
if [[ "${CI:-}" == true || -f /.dockerenv || -f /run/.containerenv ]]; then sandboxed=1; fi
if [[ "$sandboxed" -eq 0 ]]; then
    exposed=()
    for file in .aws/credentials .aws/config .azure .config/gcloud .kube/config .cargo/credentials.toml \
        .cargo/credentials .ssh .git-credentials .config/gh/hosts.yml .docker/config.json .npmrc \
        .netrc .pypirc; do
        # shellcheck disable=SC2088 # a literal ~ in the message, for the reader
        if [[ -e "$HOME/$file" ]]; then exposed+=("~/$file"); fi
    done
    if [[ ${#exposed[@]} -gt 0 && "${ALLOW_HOST:-0}" != 1 ]]; then
        die "not in a sandbox, and the app's code could read: ${exposed[*]}. Run in a container or on CI (see references/sandbox.md), or set ALLOW_HOST=1 if you accept that risk for this reviewed app"
    fi
fi

# Every variable that looks like a credential is left out of the app's environment.
credential='(TOKEN|SECRET|PASSW|CREDENTIAL|PRIVATE|API_?KEY|ACCESS_?KEY|AUTH|SESSION|COOKIE|^AWS_|^AZURE_|^GOOGLE_|^GCLOUD|^GH_|^GITHUB_|^GITLAB_|^NPM_|^CARGO_REGISTR|^DOCKER_|^SSH_)'
hidden=()
while IFS= read -r variable; do
    if [[ "$variable" =~ $credential ]]; then hidden+=("$variable"); fi
done < <(compgen -e)
# Run in the app's directory, in a subshell without those variables: the hooks, `cargo add` and
# the tests all go through here.
in_app() {
    (
        for variable in "${hidden[@]}"; do unset "$variable"; done
        cd "$work" && "$@"
    )
}

mkdir -p "$logs"
: >"$report"
say() { printf '%s\n' "$*" | tee -a "$report"; }
step() { printf '\n\033[1m==> %s: %s\033[0m\n' "$NAME" "$*"; }
failed=0
pass() { say "- ✅ $*"; }
fail() { say "- ❌ $*"; failed=1; }

say "## $NAME"
say ""
say "Left out of the app's environment: ${#hidden[@]} variables that look like credentials."
if [[ "$sandboxed" -eq 0 ]]; then
    say "Running on the host, not in a sandbox. Credential managers, such as Git Credential Manager or a keychain, can't be checked: see references/sandbox.md."
fi

step "cloning $REPOSITORY"
if [[ ! -d "$work/.git" ]]; then
    git clone --quiet --filter=blob:none --no-checkout "$REPOSITORY" "$work"
fi
git -C "$work" fetch --quiet origin
revision="$REVISION"
[[ "${UPSTREAM:-0}" == 1 ]] && revision="$(git -C "$work" rev-parse origin/HEAD)"
git -C "$work" -c advice.detachedHead=false checkout --quiet --force --detach "$revision"
git -C "$work" clean --quiet -fdx -e target
say "Commit \`${revision:0:12}\` of $REPOSITORY."
say ""

# Everything that can run code or fetch code when the app builds, for the review.
review="$(in_app bash -c '
    find . \( -name target -o -name node_modules -o -name .git \) -prune -o \
        \( -name build.rs -o -path "*/.cargo/config" -o -path "*/.cargo/config.toml" \
           -o -name rust-toolchain -o -name rust-toolchain.toml \) -print
    grep -rlE --include=Cargo.toml "proc-macro[[:space:]]*=[[:space:]]*true" . 2>/dev/null | sed "s/$/  (proc-macro crate)/"
    grep -rlE --include=Cargo.toml "git[[:space:]]*=[[:space:]]*\"|^\[patch" . 2>/dev/null | sed "s/$/  (git dependency or [patch])/"
' | grep -v '^./target/' | sort -u)"
if [[ -n "$review" ]]; then
    say "What runs or downloads code when it builds, to read first:"
    while IFS= read -r line; do say "    $line"; done <<<"$review"
else
    say "No build scripts, Cargo config, toolchain file, proc-macro crate or git dependency."
fi
say ""
if [[ "${UPSTREAM:-0}" != 1 && "$REVIEWED" != "$REVISION" ]]; then
    fail "not run: commit ${revision:0:12} isn't marked as reviewed. Read the list above and the tests' setup, then set REVIEWED=\"$REVISION\" in the project file"
    exit 1
fi

if declare -F setup >/dev/null; then
    step "setting up"
    in_app setup >"$logs/setup.log" 2>&1 || { fail "its setup failed: see setup.log"; exit 1; }
fi

# The test command as words, such as `cargo test -j 2`, without expanding any wildcards in it.
read -ra test_command <<<"$TEST_COMMAND"

failures() { grep -E '^test .* FAILED$' "$1" | sed -E 's/^test (.*) \.\.\. FAILED$/\1/' | sort -u || true; }

step "running its tests without $CRATE"
in_app "${test_command[@]}" --no-fail-fast >"$logs/without.log" 2>&1 || true
if ! grep -q '^test result:' "$logs/without.log"; then
    fail "its tests didn't run without $CRATE: see without.log"
    exit 1
fi

step "adding $CRATE"
in_app cargo add --quiet "$CRATE" --path "$(native "$CRATE_PATH")" >"$logs/add.log" 2>&1 \
    || { fail "\`cargo add\` failed: see add.log"; exit 1; }
if declare -F integrate >/dev/null; then
    in_app integrate >>"$logs/add.log" 2>&1 || { fail "wiring in $CRATE failed: see add.log"; exit 1; }
fi
copies="$(in_app cargo tree --quiet -d -i laravel-rust 2>/dev/null | grep -c '^laravel-rust v' || true)"
[[ "${copies:-0}" -gt 1 ]] && fail "the app now builds $copies copies of laravel-rust: widen $CRATE's version range"

step "running its tests with $CRATE"
in_app "${test_command[@]}" --no-fail-fast >"$logs/with.log" 2>&1 || true
if ! grep -q '^test result:' "$logs/with.log"; then
    fail "its tests didn't build with $CRATE: see with.log"
else
    broken="$(comm -13 <(failures "$logs/without.log") <(failures "$logs/with.log"))"
    already="$(failures "$logs/without.log" | grep -c . || true)"
    if [[ -n "$broken" ]]; then
        fail "tests that pass without $CRATE fail with it: $(echo "$broken" | tr '\n' ' ')"
    elif [[ "$already" -gt 0 ]]; then
        pass "$CRATE broke none of its tests ($already fail without it too: see without.log)"
    else
        pass "its tests all pass with $CRATE"
    fi
fi

if declare -F verify >/dev/null; then
    step "running $CRATE's own checks"
    if in_app verify >"$logs/verify.log" 2>&1; then
        pass "$CRATE's own checks passed"
    else
        fail "$CRATE's own checks failed: see verify.log"
    fi
fi

say ""
exit "$failed"
