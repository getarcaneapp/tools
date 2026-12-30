# syntax=docker/dockerfile:1

# Versions come from build.yaml; `just build image` passes them in.
ARG ALPINE_VERSION
ARG TRIVY_VERSION
ARG BUSYBOX_VERSION
ARG BUSYBOX_WINDOWS_VERSION
ARG GO_VERSION
ARG ACFS_VERSION
ARG RUSTIC_VERSION

FROM --platform=$BUILDPLATFORM golang:${GO_VERSION}-alpine AS acfs-builder
ARG TARGETOS
ARG TARGETARCH
ARG TARGETVARIANT
ARG GO_VERSION
ARG ACFS_VERSION

RUN apk add --no-cache ca-certificates git

RUN git clone --depth 1 --branch "acfs/v${ACFS_VERSION}" \
      https://github.com/getarcaneapp/kit.git /kit

WORKDIR /kit/acfs

RUN case "${TARGETARCH}/${TARGETVARIANT}" in \
    amd64/*) acfs_goarch='amd64' ;; \
    386/*) acfs_goarch='386' ;; \
    arm64/*) acfs_goarch='arm64' ;; \
    arm/v7) acfs_goarch='arm' ;; \
    ppc64le/*) acfs_goarch='ppc64le' ;; \
    riscv64/*) acfs_goarch='riscv64' ;; \
    s390x/*) acfs_goarch='s390x' ;; \
    *) echo "unsupported TARGETARCH/TARGETVARIANT: ${TARGETARCH}/${TARGETVARIANT}" >&2; exit 1 ;; \
    esac && \
    acfs_goenv="GOOS=${TARGETOS} GOARCH=${acfs_goarch}" ; \
    [ "${acfs_goarch}" != "arm" ] || acfs_goenv="${acfs_goenv} GOARM=7" ; \
    acfs_pkg='kit.getarcane.app/acfs/internal/version' ; \
    env CGO_ENABLED=0 ${acfs_goenv} \
    go build -trimpath -buildvcs=false \
      -ldflags "-s -w -X ${acfs_pkg}.Version=v${ACFS_VERSION} -X ${acfs_pkg}.Revision=$(git rev-parse HEAD) -X ${acfs_pkg}.BuildTime=$(TZ=UTC git log -1 --format=%cd --date=format-local:%Y-%m-%dT%H:%M:%SZ)" \
      -o "/out/usr/local/bin/acfs$(env ${acfs_goenv} go env GOEXE)" ./cmd

FROM --platform=$BUILDPLATFORM golang:${GO_VERSION}-alpine AS trivy-fetcher
ARG TARGETARCH
ARG TARGETVARIANT
ARG TRIVY_VERSION

RUN apk add --no-cache curl tar

WORKDIR /work

COPY checksums/trivy.txt /checksums/trivy_checksums.txt

# Trivy publishes no riscv64 binary, so that one is compiled from the same release.
RUN if [ "${TARGETARCH}" = riscv64 ]; then \
      CGO_ENABLED=0 GOOS=linux GOARCH=riscv64 go install -trimpath \
        -ldflags "-s -w -X github.com/aquasecurity/trivy/pkg/version/app.ver=${TRIVY_VERSION}" \
        "github.com/aquasecurity/trivy/cmd/trivy@v${TRIVY_VERSION}" && \
      install -Dm755 "$(find /go/bin -name trivy)" /out/usr/local/bin/trivy; \
      exit; \
    fi; \
    case "${TARGETARCH}/${TARGETVARIANT}" in \
    amd64/*) trivy_arch='64bit' ;; \
    386/*) trivy_arch='32bit' ;; \
    arm64/*) trivy_arch='ARM64' ;; \
    arm/v7) trivy_arch='ARM' ;; \
    ppc64le/*) trivy_arch='PPC64LE' ;; \
    s390x/*) trivy_arch='s390x' ;; \
    *) echo "unsupported TARGETARCH/TARGETVARIANT: ${TARGETARCH}/${TARGETVARIANT}" >&2; exit 1 ;; \
    esac && \
    trivy_file="trivy_${TRIVY_VERSION}_Linux-${trivy_arch}.tar.gz" && \
    curl -fsSLO "https://github.com/aquasecurity/trivy/releases/download/v${TRIVY_VERSION}/${trivy_file}" && \
    grep "  ${trivy_file}$" /checksums/trivy_checksums.txt | sha256sum -c - && \
    tar -xzf "${trivy_file}" trivy && \
    install -Dm755 trivy /out/usr/local/bin/trivy

# Later stages copy these files, not build.yaml, so other edits to it don't recompile BusyBox.
FROM --platform=$BUILDPLATFORM alpine:${ALPINE_VERSION} AS config

RUN apk add --no-cache yq-go

COPY build.yaml /build.yaml

RUN yq -r '.busybox.config[] | . + "=y"' /build.yaml > /busybox.config && \
    yq -r '.busybox.applets[]' /build.yaml > /applets.txt

FROM alpine:${ALPINE_VERSION} AS busybox-builder
ARG BUSYBOX_VERSION

RUN apk add --no-cache build-base bzip2 curl linux-headers perl

WORKDIR /work

COPY checksums/busybox.sha256 /checksums/busybox.tar.bz2.sha256
COPY --from=config /busybox.config /applets.txt /tmp/

RUN curl -fsSLO "https://busybox.net/downloads/busybox-${BUSYBOX_VERSION}.tar.bz2" && \
    sha256sum -c /checksums/busybox.tar.bz2.sha256 && \
    tar -xjf "busybox-${BUSYBOX_VERSION}.tar.bz2"

WORKDIR /work/busybox-${BUSYBOX_VERSION}

RUN make allnoconfig && \
    while IFS='=' read -r key value; do \
      [ -n "${key}" ] || continue; \
      sed -i \
        -e "/^${key}=.*/d" \
        -e "/^# ${key} is not set/d" \
        .config && \
      printf '%s=%s\n' "${key}" "${value}" >> .config; \
    done < /tmp/busybox.config && \
    yes n | make oldconfig

RUN make -j"$(getconf _NPROCESSORS_ONLN)"

RUN install -Dm755 busybox /out/bin/busybox && \
    mkdir -p /out/root/.cache && \
    while IFS= read -r applet; do \
      [ -n "${applet}" ] || continue; \
      ln -s /bin/busybox "/out/bin/${applet}"; \
    done < /tmp/applets.txt

# Distroless isn't published for linux/386 (32-bit x86), so 386 builds use the amd64 base.
# That is safe because the base contains no compiled programs.
FROM --platform=${TARGETPLATFORM/386/amd64} gcr.io/distroless/static-debian13 AS busybox-runtime
COPY --from=busybox-builder /out/bin/ /bin/
COPY --from=busybox-builder /out/root/.cache /root/.cache

USER ""

ENV PATH="/usr/local/bin:/bin" \
    TMPDIR="/tmp" \
    XDG_CACHE_HOME="/root/.cache"

ENTRYPOINT []

FROM --platform=$BUILDPLATFORM debian:trixie-slim AS busybox-windows-builder
ARG BUSYBOX_WINDOWS_VERSION

RUN apt-get update && \
    apt-get install -y --no-install-recommends \
      bzip2 ca-certificates gcc gcc-mingw-w64-x86-64 git libc6-dev make

RUN git clone --depth 1 --branch "${BUSYBOX_WINDOWS_VERSION}" \
      https://github.com/rmyorston/busybox-w32.git /busybox

WORKDIR /busybox

COPY --from=config /applets.txt /tmp/applets.txt

RUN git rev-parse HEAD | grep "^${BUSYBOX_WINDOWS_VERSION##*-g}" && \
    make mingw64_defconfig && \
    make -j"$(nproc)" && \
    mkdir -p /out/bin /out/tmp /out/root/.cache && \
    while IFS= read -r applet; do \
      [ -n "${applet}" ] || continue; \
      cp busybox.exe "/out/bin/${applet}.exe"; \
    done < /tmp/applets.txt

FROM --platform=$BUILDPLATFORM alpine:${ALPINE_VERSION} AS trivy-windows-fetcher
ARG TRIVY_VERSION

RUN apk add --no-cache ca-certificates curl

WORKDIR /work

COPY checksums/trivy.txt /checksums/trivy_checksums.txt

RUN trivy_file="trivy_${TRIVY_VERSION}_windows-64bit.zip" && \
    curl -fsSLO "https://github.com/aquasecurity/trivy/releases/download/v${TRIVY_VERSION}/${trivy_file}" && \
    grep "  ${trivy_file}$" /checksums/trivy_checksums.txt | sha256sum -c - && \
    unzip "${trivy_file}" trivy.exe

FROM --platform=$BUILDPLATFORM alpine:${ALPINE_VERSION} AS rustic-windows-fetcher
ARG RUSTIC_VERSION

RUN apk add --no-cache ca-certificates curl

WORKDIR /work

COPY checksums/rustic.sha256 /checksums/rustic.sha256

RUN rustic_file="rustic-v${RUSTIC_VERSION}-x86_64-pc-windows-gnu.tar.gz" && \
    curl -fsSLO "https://github.com/rustic-rs/rustic/releases/download/v${RUSTIC_VERSION}/${rustic_file}" && \
    sha256sum -c /checksums/rustic.sha256 && \
    tar -xzf "${rustic_file}" rustic.exe

FROM mcr.microsoft.com/windows/nanoserver:ltsc2022 AS nanoserver-10.0.20348
FROM mcr.microsoft.com/windows/nanoserver:ltsc2025 AS nanoserver-10.0.26100

FROM nanoserver-${TARGETOSVERSION:-10.0.26100} AS rustic-windows
USER ContainerAdministrator
COPY --from=rustic-windows-fetcher /work/rustic.exe /rustic.exe
ENTRYPOINT ["C:\\rustic.exe"]

FROM ghcr.io/rustic-rs/rustic:v${RUSTIC_VERSION} AS rustic-linux

FROM rustic-${TARGETOS} AS rustic

FROM nanoserver-${TARGETOSVERSION:-10.0.26100} AS tools-windows
USER ContainerAdministrator
ENV PATH="C:\\usr\\local\\bin;C:\\bin;C:\\Windows\\system32;C:\\Windows"
COPY --from=busybox-windows-builder /out/ /
COPY --from=trivy-windows-fetcher /work/trivy.exe /usr/local/bin/trivy.exe
COPY --from=acfs-builder /out/usr/local/bin/ /usr/local/bin/

FROM busybox-runtime AS tools-linux
COPY --from=trivy-fetcher /out/usr/local/bin/trivy /usr/local/bin/trivy
COPY --from=acfs-builder /out/usr/local/bin/acfs /usr/local/bin/acfs

FROM tools-${TARGETOS}

ARG GO_VERSION
ARG ACFS_VERSION

LABEL app.getarcane.tools.acfs.version="${ACFS_VERSION}" \
    app.getarcane.tools.acfs.go-version="${GO_VERSION}"
