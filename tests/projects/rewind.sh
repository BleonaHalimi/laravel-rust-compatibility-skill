# A music history app: a JSON API on Laravel Rust 0.4 and SQLite. Used to test the harness itself.
REPOSITORY="https://github.com/aaronarich/rewind"
REVISION="10f0b228d6d40ed8ef4f0f90e4fd82ca66471b0b"
# Reviewed 26 December 2026: .cargo/config.toml only sets build-dir; build.rs only sets
# rerun-if-changed.
REVIEWED="$REVISION"
CRATE="noop-crate"
CRATE_PATH="tests/fixtures/noop-crate"

verify() {
    # No variable that looks like a credential reaches the app.
    ! env | grep -qE '^(GITHUB_TOKEN|ACTIONS_RUNTIME_TOKEN|ACTIONS_ID_TOKEN_REQUEST_TOKEN|FAKE_API_KEY)='
}
