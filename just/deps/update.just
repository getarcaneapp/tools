set working-directory := '../..'

semver := '^[0-9]+\.[0-9]+\.[0-9]+$'
semver_prerelease := '^[0-9]+\.[0-9]+\.[0-9]+([.-][0-9A-Za-z.-]+)?$'

[default]
[private]
list:
    @{{ just_executable() }} --justfile {{ justfile() }} --list deps::update

all: alpine trivy busybox go acfs rustic

# Latest stable release branch
[script('bash')]
alpine: _clean
    set -euo pipefail
    version=$(curl -fsSL https://alpinelinux.org/releases.json | yq -p json -r '.latest_stable' | sed 's/^v//')
    {{ just_executable() }} deps update _set alpine "$version" '^[0-9]+\.[0-9]+$'

# Latest stable release and its checksums
[script('bash')]
trivy: _clean
    set -euo pipefail
    # The releases/latest web page is not always reachable, so read the tags over git.
    # A tag whose release assets are not published yet fails at the checksum download.
    version=$(git ls-remote --tags https://github.com/aquasecurity/trivy 'refs/tags/v*' |
        cut -d/ -f3 | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' | sort -V | tail -n1 | sed 's/^v//')
    upstream=$(curl -fsSL "https://github.com/aquasecurity/trivy/releases/download/v${version}/trivy_${version}_checksums.txt")
    checksums=()
    for asset in Linux-{32bit,64bit,ARM,ARM64,PPC64LE,s390x}.tar.gz windows-64bit.zip; do
        file="trivy_${version}_${asset}"
        match=$(grep -E "^[0-9a-f]{64}  ${file}$" <<<"$upstream" || true)
        if [ -z "$match" ] || [ "$(wc -l <<<"$match")" -ne 1 ]; then
            echo "Expected exactly one upstream checksum for $file, found: ${match:-none}" >&2
            exit 1
        fi
        checksums+=("$match")
    done
    printf '%s\n' "${checksums[@]}" > checksums/trivy.txt
    {{ just_executable() }} deps update _set trivy "$version" '{{ semver }}'

# Latest release and its checksum
[script('bash')]
busybox: _clean
    set -euo pipefail
    version=$(curl -fsSL https://busybox.net/downloads/ |
        grep -Eo 'busybox-[0-9]+\.[0-9]+\.[0-9]+\.tar\.bz2' |
        sed -e 's/^busybox-//' -e 's/\.tar\.bz2$//' | sort -V | tail -n1)
    file="busybox-${version}.tar.bz2"
    checksum=$(curl -fsSL "https://busybox.net/downloads/${file}.sha256")
    if ! grep -Eq "^[0-9a-f]{64}  ${file}$" <<<"$checksum"; then
        echo "Invalid upstream checksum for $file: $checksum" >&2
        exit 1
    fi
    printf '%s\n' "$checksum" > checksums/busybox.sha256
    {{ just_executable() }} deps update _set busybox "$version" '{{ semver }}'
    windows=$(git ls-remote --tags https://github.com/rmyorston/busybox-w32 'refs/tags/FRP-*' |
        cut -d/ -f3 | grep -v '\^{}$' | sort -V | tail -n1)
    {{ just_executable() }} deps update _set busybox_windows "$windows" '^FRP-[0-9]+-g[0-9a-f]+$'

# Latest stable Go release, used to build ACFS
[script('bash')]
go: _clean
    set -euo pipefail
    version=$(curl -fsSL 'https://go.dev/dl/?mode=json' | yq -p json -r '[.[] | select(.stable)][0].version' | sed 's/^go//')
    {{ just_executable() }} deps update _set go "$version" '{{ semver }}'

# Latest acfs/vX.Y.Z tag in getarcaneapp/kit
[script('bash')]
acfs: _clean
    set -euo pipefail
    # Annotated tags are also listed as a peeled ^{} entry.
    version=$(git ls-remote --tags https://github.com/getarcaneapp/kit 'refs/tags/acfs/v*' |
        cut -d/ -f4 | grep -v '\^{}$' | sort -V | tail -n1 | sed 's/^v//')
    {{ just_executable() }} deps update _set acfs "$version" '{{ semver_prerelease }}'

# Latest stable release and its Windows checksum
[script('bash')]
rustic: _clean
    set -euo pipefail
    version=$(git ls-remote --tags https://github.com/rustic-rs/rustic 'refs/tags/v*' |
        cut -d/ -f3 | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' | sort -V | tail -n1 | sed 's/^v//')
    file="rustic-v${version}-x86_64-pc-windows-gnu.tar.gz"
    checksum=$(curl -fsSL "https://github.com/rustic-rs/rustic/releases/download/v${version}/${file}.sha256" | tr -d '[:space:]')
    if ! [[ "$checksum" =~ ^[0-9a-f]{64}$ ]]; then
        echo "Invalid upstream checksum for $file: $checksum" >&2
        exit 1
    fi
    printf '%s  %s\n' "$checksum" "$file" > checksums/rustic.sha256
    {{ just_executable() }} deps update _set rustic "$version" '{{ semver }}'

# Each bump commits build.yaml and checksums/ whole, so refuse to sweep in unrelated edits
[script('bash')]
_clean:
    if ! git diff --quiet HEAD -- build.yaml checksums; then
        echo 'build.yaml or checksums/ has uncommitted changes; commit them first.' >&2
        exit 1
    fi

# Check a version's format, write it to build.yaml, regenerate the manifest, and commit the bump
[script('bash')]
_set component version pattern:
    set -euo pipefail
    version={{ quote(version) }}
    pattern={{ quote(pattern) }}
    if ! [[ "$version" =~ $pattern ]]; then
        echo "Invalid {{ component }} version from upstream: '$version'" >&2
        exit 1
    fi
    current=$(yq -er '.versions.{{ component }}' build.yaml)
    # yq -i would strip the blank lines from build.yaml.
    sed -i.bak -E "/^versions:/,/^$/ s/^(  {{ component }}: ).*/\1\"$version\"/" build.yaml
    rm build.yaml.bak
    if [ "$(yq -r '.versions.{{ component }}' build.yaml)" != "$version" ]; then
        echo "Could not write {{ component }} $version to build.yaml" >&2
        exit 1
    fi
    {{ just_executable() }} generate manifest
    if git diff --quiet HEAD -- build.yaml checksums; then
        echo "{{ component }}: $version is already the latest"
        exit 0
    fi
    echo "{{ component }}: $current -> $version"
    git commit --quiet -m "chore(deps): bump {{ component }} to $version" -- build.yaml checksums
