# Runtime Binary Manifest

Generated from `build.yaml`; run `just generate manifest` to regenerate.

First-party binaries shipped in the final runtime image.

| Binary | Version | Build toolchain | Source | Checksum | License |
|---|---|---|---|---|---|
| ACFS | 0.11.0 | Go 1.27.5 | <https://github.com/getarcaneapp/kit/releases/tag/acfs/v0.11.0> | Built from source in-image at the pinned kit tag (module checksums verified via sum.golang.org) | BSD-3-Clause |

Third-party binaries shipped in the final runtime image.

| Binary | Version | Source | Checksum | License |
|---|---|---|---|---|
| Trivy | 0.77.0 | <https://github.com/aquasecurity/trivy/releases/tag/v0.77.0> | [trivy.txt](trivy.txt); riscv64 is built from source in-image | Apache-2.0 |
| BusyBox | 1.38.0 | <https://busybox.net/downloads/busybox-1.38.0.tar.bz2> | [busybox.sha256](busybox.sha256) | GPL-2.0-only |
| BusyBox for Windows | FRP-6354-g5f09fb446 | <https://github.com/rmyorston/busybox-w32/tree/FRP-6354-g5f09fb446> | Built from source in-image at the commit named in the tag | GPL-2.0-only |
| Rustic (`rustic` image) | 0.12.1 | <https://github.com/rustic-rs/rustic/releases/tag/v0.12.1> | [rustic.sha256](rustic.sha256) for Windows; Linux is the upstream image | Apache-2.0 OR MIT |

The ACFS binary is built from source in-image from the pinned kit
monorepo tag, with Go module checksums verified via sum.golang.org. The CA certificate bundle comes from
the `gcr.io/distroless/static-debian13` base image and is not treated as a separately
versioned executable binary.
