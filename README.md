# Arcane Toolbox Image

Minimal runtime toolbox image for Arcane volume browsing, security scans and other tools.

## What this image contains

The final image is built on
[`gcr.io/distroless/static-debian13`](https://github.com/GoogleContainerTools/distroless),
which provides the CA certificates, time zone data, and `/etc/passwd`. Distroless isn't published
for `linux/386`, so that image uses the `amd64` base, which contains no compiled programs.
On top of the base, the image adds only:

- `trivy` (installed at `/usr/local/bin/trivy`)
- The first-party `acfs` binary (installed at `/usr/local/bin/acfs`)
  for root-confined filesystem reads, traversal, and batch mutations
- A statically linked BusyBox binary at `/bin/busybox`
- A curated set of BusyBox applets exposed as standalone commands in `/bin`:
  - `sh`
  - `sleep`
  - `find`
  - `gzip`
  - `stat`
  - `readlink`
  - `head`
  - `rm`
  - `mkdir`
  - `mv`
  - `rmdir`
  - `mktemp`
  - `tar`
  - `test`
  - `chown`
  - `chmod`
- A writable cache directory at `/root/.cache`

The base also provides these paths, which Arcane relies on:

- CA certificates bundle at `/etc/ssl/certs/ca-certificates.crt`
- Writable `/tmp` (mode `1777`)

## Windows

The same tags include variants for Windows Server 2022 and 2025 (`windows/amd64`),
used by Arcane agents on Windows container hosts. They are built on `nanoserver`
with the same commands at the same paths, as `.exe` files. BusyBox comes from
[busybox-w32](https://github.com/rmyorston/busybox-w32), which has no `chown`.

The Windows images are assembled on Linux builders, so their stages must not use `RUN`.

## Rustic image

This repo also publishes `getarcaneapp/rustic:vX.Y.Z` to GHCR and Docker Hub, which
Arcane uses for backups. On Linux it is the upstream `ghcr.io/rustic-rs/rustic` image unchanged. For
Windows, which upstream has no image for, it packages the official Windows release.

## Versions and provenance

Pinned versions, source URLs, and checksum verification details are tracked in
[`checksums/manifest.md`](checksums/manifest.md) (generated from `build.yaml`
by `just deps update` and `just generate manifest`) alongside the per-binary checksum files in `checksums/`.
`acfs` is built from source in-image at a pinned release tag of the
[`getarcaneapp/kit`](https://github.com/getarcaneapp/kit) monorepo
(tags `acfs/vX.Y.Z`); Go module dependencies are verified via sum.golang.org.

## Trivy database mirror

This repo also mirrors the three Trivy OCI databases needed for
[Trivy self-hosting](https://trivy.dev/docs/latest/guide/advanced/self-hosting/)
to `ghcr.io/getarcaneapp` and `docker.io/getarcaneapp` on a 6-hour cron:

| Database | GHCR | Docker Hub |
|---|---|---|
| Vulnerability DB    | `ghcr.io/getarcaneapp/trivy-db:2`          | `docker.io/getarcaneapp/trivy-db:2`          |
| Java DB             | `ghcr.io/getarcaneapp/trivy-java-db:1`     | `docker.io/getarcaneapp/trivy-java-db:1`     |
| Checks (misconfig)  | `ghcr.io/getarcaneapp/trivy-checks:1`      | `docker.io/getarcaneapp/trivy-checks:1`      |

The Docker Hub namespace is in the
[Docker Sponsored Open Source](https://www.docker.com/community/open-source/) program,
so pulls from it are not rate-limited.

The mirror runs via
[`.depot/workflows/mirror-trivy-db.yaml`](.depot/workflows/mirror-trivy-db.yaml)
(Depot CI, production) with an equivalent
[`.github/workflows/mirror-trivy-db.yaml`](.github/workflows/mirror-trivy-db.yaml),
and copies upstream OCI artifacts verbatim — the mirrored digest matches
upstream exactly. Mirror entries are declared in [`build.yaml`](build.yaml)
under `mirrors:`. Mirrored artifacts are signed with the same cosign key as
`ghcr.io/getarcaneapp/tools` and have GitHub provenance attestations attached.

The toolbox image itself is published to both `ghcr.io/getarcaneapp/tools`
and `docker.io/getarcaneapp/tools` on `v*` tag pushes, using the same tags
(`X.Y.Z`, `X.Y`, `X`, `latest`, `sha-<commit>`) on both registries.

To point Trivy at the mirror (Trivy tries the listed repositories in order):

```sh
trivy image \
  --db-repository            docker.io/getarcaneapp/trivy-db:2,ghcr.io/getarcaneapp/trivy-db:2 \
  --java-db-repository       docker.io/getarcaneapp/trivy-java-db:1,ghcr.io/getarcaneapp/trivy-java-db:1 \
  --checks-bundle-repository docker.io/getarcaneapp/trivy-checks:1,ghcr.io/getarcaneapp/trivy-checks:1 \
  <image>
```

## Building

The build is driven by `build.yaml` (versions, target platforms, BusyBox
config flags, applet symlinks). It is the only place versions are set: the
`Dockerfile` has no default versions, so build through `just`. The recipes live
in `just/`, grouped by the root `Justfile`.

Prereqs:

- [`just`](https://just.systems/)
- [`yq`](https://github.com/mikefarah/yq) v4+
- `docker` with `buildx`
- [`oras`](https://oras.land/), only for `just mirror trivy`
- [`git-cliff`](https://git-cliff.org/) and [`gh`](https://cli.github.com/), only for `just release image`

Common recipes:

```sh
just                                     # list commands
just build image                         # build and load ghcr.io/getarcaneapp/tools:dev
just build image my-tools:test           # build and load under another tag
just build image --platform linux/arm64  # build for a specific platform
just build image <tag> --push            # build every published platform and push
just test image                          # check the built image's runtime contract
just test image my-tools:test            # check another image
just deps update acfs                    # update and commit one component
just deps update all                     # update every component, one commit each
just generate manifest                   # regenerate checksums/manifest.md
just release config                      # print the inputs the build workflows use
just mirror trivy --dry-run              # resolve mirror digests without pushing
just mirror trivy                        # mirror Trivy databases
```

`just deps update` takes `alpine`, `trivy`, `busybox`, `go`, `acfs`, `rustic`, or `all`. It
writes the newest upstream version to `build.yaml`, refreshes the checksum file,
regenerates the manifest, and commits each bumped component separately as
`chore(deps): bump <component> to <version>`. It pushes nothing. After editing a
version in `build.yaml` by hand, run `just generate manifest`.

Trivy, BusyBox, and Rustic checksums come from their official upstream release files and
are verified during the image build. Trivy has no riscv64 release, so that binary is compiled
from the same version, with Go modules verified via sum.golang.org. ACFS has no checksum file because it is
built from source at a pinned tag. Alpine, Go, and distroless are consumed as container
base images and have none either. Distroless has no version tags, so each build uses its
current Debian 13 image.

## Releasing

```sh
just release image --test    # preview the next version and its changelog
just release image           # release it from an up-to-date main
just release image --minor   # force the bump: --patch, --minor, or --major
just release image 1.2.3     # release an exact version
```

The version comes from the conventional commits since the latest tag: any `feat`
is a minor bump, anything else is a patch. After you confirm, the recipe updates
`CHANGELOG.md` and the manifest, commits, pushes the `vX.Y.Z` tag, and creates the
GitHub release. The tag starts
[`.depot/workflows/build.yaml`](.depot/workflows/build.yaml), which tests,
publishes, and signs the image.
