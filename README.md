# Foundries project template

Build a [meta-foundries](https://github.com/foundriesio/meta-foundries) OS image and Docker Compose apps, then publish them together as a device update. With GitHub Actions, push to `main` to build and push an `update_*` tag to publish. You can also [build and publish locally](#build-and-publish-locally).

## Configure the update server

Deploy a public-facing Foundries [Update Server](https://github.com/foundriesio/update-server/) reachable by your build host and devices. In the server’s **Settings**, create an API token with the `updates:read-update` scope. 

Before building a device image, replace `https://TODO` in `FIO_DEVICE_API` and `FIO_OAUTH_API` with your server URL. Keep the `/v1/devices` and `/oauth2` paths. Update the [shared Yocto configuration](yocto/include/common.yml) with these values.

## Set up GitHub Actions

1. In **Settings → Actions → Runners → New self-hosted runner**, select Linux x64 and follow the registration and startup commands. Keep the default labels and add `yocto` to at least one runner. [Runner setup](https://docs.github.com/en/actions/how-tos/manage-runners/self-hosted-runners/add-runners)
2. Give the runner account access to Docker. Install Git, Bash, `wget`, `curl`, `jq`, Python 3 with tar extraction filters, and `ostree`.
3. Under **Settings → Secrets and variables → Actions**, configure the settings below. Create the storage root and its `kas/` subdirectory before the first build. All runners need write access to the same storage at the same absolute path.
4. Change the sample service’s `image:` to `ghcr.io/<your-owner>/matrix`. The repository’s `GITHUB_TOKEN` needs write access to its GHCR packages. [Sample Compose file](composeapps/matrix/docker-compose.yml). This allows the builds to use layer caching to help minimize build times.

| Actions setting | Value |
| --- | --- |
| Variable `NFS_ROOT` | Persistent build storage, e.g. `/srv/foundries`. Defaults to `/var/code/reckless-corp/storage`. |
| Variable `UPDATE_SERVER_URL` | Server base URL, e.g. `https://updates.example.com`. |
| Secret `UPDATE_SERVER_TOKEN` | The update-server API token. |

## Build and publish in CI

On each push to `main`, CI looks up separate archives for `yocto/` and `composeapps/`. Each lookup uses the Git hashes of the directory and its build workflow. On a cache miss, CI builds all machines or all apps for that component. An app-only change reuses the existing OS archive. [Build workflow](.github/workflows/main.yml)

After the build succeeds, check out the built commit and tag it.

```sh
git tag update_v1
git push origin update_v1
```

The tag workflow requires both archives. For each machine, it combines the OSTree repository with the apps, prepares static deltas for deployed commits available in storage, and uploads one update. For `uno-q`, this example creates update `v1_uno-q` under the server tag `uno-q`. Select the update in the server UI to create a rollout. [Publish workflow](.github/workflows/tag.yml)

## Work on Yocto

CI discovers machines from tracked `yocto/<machine>.yml` kas configurations. Start from `qemux86-64.yml` or `uno-q.yml`. Put custom recipes in a project layer and enable it in [yocto/include/common.yml](yocto/include/common.yml). For each new machine, commit a matching `.archive` file with one deploy filename or glob per line. CI includes the OSTree repository automatically. [Example archive list](yocto/uno-q.archive)

```sh
./yocto/build.sh uno-q.yml          # Build from the repository root
./yocto/build.sh uno-q.yml shell    # Open a kas shell to run BitBake
```

The script downloads kas-container and keeps build data under `yocto/.build/`. Set `DL_DIR` and `SSTATE_DIR` to reuse existing caches.

## Work on ComposeApps

Create `composeapps/<app>/docker-compose.yml` using a lowercase app name. Define services, ports, and volumes as in any Compose project. For each service built from a Dockerfile, set `build.context`, a writable GHCR `image:`, and the target `build.platforms`. Use the same platforms for all built services in an app. CI discovers committed Compose files, pushes images to GHCR, and pins them by digest in the published app. [Matrix example](composeapps/matrix/docker-compose.yml)

## Build and publish locally

On Linux, install Docker with Buildx, `wget`, and a [`composectl`](https://github.com/foundriesio/composeapp/releases).

### Build Yocto
```sh
./yocto/build.sh <platform>.yml
```

This performs a Yocto build using kas-container and stores the output under `yocto/.build`

### Build ComposeApps
```sh
ARCHS=arm64 ./composeapps/build.sh
```

This builds every app into `composeapps/.build/` without a registry push. Omit `ARCHS` to build for both `amd64` and `arm64`.

### Publish build
To upload, install `ostree` and `fiocli`, then set `UPDATE_SERVER_URL` and `UPDATE_SERVER_TOKEN` in your shell. [fiocli download](https://github.com/foundriesio/update-server/releases/tag/v1.0)

```sh
fiocli login project "$UPDATE_SERVER_URL" --token "$UPDATE_SERVER_TOKEN"
./publish-update <tag> <update name>
./publish-update main v1_first-build
```

The arguments are the server tag and update name. If you built multiple machines, select one with `--ostree-repo yocto/.build/work/build/tmp/deploy/images/<machine>/ostree_repo`. Use `--apps DIR` for a custom app store.
