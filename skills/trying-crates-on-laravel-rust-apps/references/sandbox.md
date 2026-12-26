# Running apps in a sandbox

`try-app.sh` removes credential-looking environment variables before an app's code runs. That's a backstop, not a sandbox. The code still runs as you, so it can read files in your home folder, such as `~/.aws/credentials`, `~/.cargo/credentials.toml` and `~/.ssh`. It can also reach a credential manager, such as Git Credential Manager or the system keychain, and the network.

So `try-app.sh` refuses to start outside CI or a container while credential files are in your home folder, unless you set `ALLOW_HOST=1`. Prefer one of these instead.

## On CI (simplest)

Use `examples/compatibility.yml`. Each job runs on a fresh GitHub-hosted runner that is thrown away afterwards. The workflow has `permissions: contents: read` and `persist-credentials: false`, and passes no secrets. `CI=true` is set for you.

## In a container, on your own machine

The container gets only the crate's committed files, read-only. It gets none of your environment variables, home folder or Docker socket, and no extra privileges:

```shell
# A clean copy of the crate: committed files only, no .env, no target/.
git -C path/to/your-crate archive --format=tar HEAD | (mkdir -p /tmp/crate && tar -x -C /tmp/crate)

docker volume create try-apps-work

docker run --rm -it \
  -v /tmp/crate:/crate:ro \
  -v try-apps-work:/work \
  --cap-drop ALL --security-opt no-new-privileges \
  --memory 6g --cpus 4 --pids-limit 2048 \
  rust:1-bookworm bash
```

In PowerShell, write the line continuations as backticks, and use a Windows path such as `${env:TEMP}\crate` for the copy.

Inside the container, check that it's clean before running anything:

```shell
env | grep -Ei 'token|secret|key|password|aws|cargo_registry' || echo "no credentials in the environment"
ls -a ~
```

Then run the harness from the read-only copy, writing only to the volume:

```shell
cd /crate
WORK_DIR=/work bash scripts/compatibility/try-app.sh scripts/compatibility/projects/<app>.sh
```

`try-app.sh` sees `/.dockerenv` and knows it's in a container.

- **Network.** The apps' builds need the network to download crates. If an app needs a database, start one on a private Docker network (`docker network create try-apps`, then `--network try-apps` on both containers), with no ports published to your machine, and point the app's `setup` at it.
- **Cleaning up.** `docker volume rm try-apps-work` when you're done. Keep it between runs to keep the build cache.

### Stronger: run the tests with no network

Code that can't reach the network can't send anything it reads. Split the run in two: download with the network on, then build and test with it off. `cargo fetch` only downloads, and runs none of the app's code, so the network is never on while strangers' code runs:

```shell
# 1. With the network: download every dependency of the app, with your crate already added.
docker run --rm -e CARGO_HOME=/work/.cargo -v /tmp/crate:/crate:ro -v try-apps-work:/work \
  rust:1-bookworm bash -c 'cd /work/<app> && cargo fetch'

# 2. Without it: build and test offline, from the same volume and the same CARGO_HOME.
docker run --rm --network none -e CARGO_HOME=/work/.cargo \
  -v /tmp/crate:/crate:ro -v try-apps-work:/work \
  --cap-drop ALL --security-opt no-new-privileges rust:1-bookworm \
  bash -c 'cd /work/<app> && cargo test --offline --no-fail-fast'
```

Run `try-app.sh` once first, or clone and `cargo add` by hand, so the app's folder is on the volume with your crate added.

Do this when a crate or an app looks unusual. An app whose tests need a database server can still reach one on a private Docker network, with `--network try-apps` and no route out (`docker network create --internal try-apps`).

## On the host anyway

Only for an app whose commit you've reviewed, and when the user accepts the risk:

```shell
ALLOW_HOST=1 WORK_DIR=target/try-apps bash scripts/try-app.sh projects/<app>.sh
```

Tell the user which credential files the app's code could read, as `try-app.sh` lists them. Never use `ALLOW_HOST=1` with `UPSTREAM=1`: the script refuses unreviewed commits outside CI anyway.
