set working-directory := '..'

[default]
[private]
list:
    @{{ just_executable() }} --justfile {{ justfile() }} --list generate

# Write checksums/manifest.md from the versions in build.yaml
[script('bash')]
manifest:
    set -euo pipefail
    trivy=$(yq -er '.versions.trivy' build.yaml)
    busybox=$(yq -er '.versions.busybox' build.yaml)
    go=$(yq -er '.versions.go' build.yaml)
    acfs=$(yq -er '.versions.acfs' build.yaml)
    busybox_windows=$(yq -er '.versions.busybox_windows' build.yaml)
    rustic=$(yq -er '.versions.rustic' build.yaml)
    cat > checksums/manifest.md <<MANIFEST
    # Runtime Binary Manifest

    Generated from \`build.yaml\`; run \`just generate manifest\` to regenerate.

    First-party binaries shipped in the final runtime image.

    | Binary | Version | Build toolchain | Source | Checksum | License |
    |---|---|---|---|---|---|
    | ACFS | $acfs | Go $go | <https://github.com/getarcaneapp/kit/releases/tag/acfs/v$acfs> | Built from source in-image at the pinned kit tag (module checksums verified via sum.golang.org) | BSD-3-Clause |

    Third-party binaries shipped in the final runtime image.

    | Binary | Version | Source | Checksum | License |
    |---|---|---|---|---|
    | Trivy | $trivy | <https://github.com/aquasecurity/trivy/releases/tag/v$trivy> | [trivy.txt](trivy.txt); riscv64 is built from source in-image | Apache-2.0 |
    | BusyBox | $busybox | <https://busybox.net/downloads/busybox-$busybox.tar.bz2> | [busybox.sha256](busybox.sha256) | GPL-2.0-only |
    | BusyBox for Windows | $busybox_windows | <https://github.com/rmyorston/busybox-w32/tree/$busybox_windows> | Built from source in-image at the commit named in the tag | GPL-2.0-only |
    | Rustic (\`rustic\` image) | $rustic | <https://github.com/rustic-rs/rustic/releases/tag/v$rustic> | [rustic.sha256](rustic.sha256) for Windows; Linux is the upstream image | Apache-2.0 OR MIT |

    The ACFS binary is built from source in-image from the pinned kit
    monorepo tag, with Go module checksums verified via sum.golang.org. The CA certificate bundle comes from
    the \`gcr.io/distroless/static-debian13\` base image and is not treated as a separately
    versioned executable binary.
    MANIFEST
