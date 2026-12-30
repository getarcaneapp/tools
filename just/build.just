import 'settings.just'

set working-directory := '..'

[default]
[private]
list:
    @{{ just_executable() }} --justfile {{ justfile() }} --list build

# Build and load for this machine; --push publishes every platform in build.yaml, --platform overrides both
[arg('platform', long)]
[arg('push', long, value='--push')]
[script('bash')]
image tag=`yq -r '.image.local_tag' build.yaml` push='' platform='':
    set -euo pipefail
    platform={{ quote(platform) }}
    if [ -n '{{ push }}' ] && [ -z "$platform" ]; then
        platform=$(yq -r '.platforms.publish + .platforms.windows | join(",")' build.yaml)
    fi
    versions=$(yq -r '{{ build_args }}' build.yaml)
    args=()
    while IFS= read -r version; do
        args+=(--build-arg "$version")
    done <<<"$versions"
    docker buildx build {{ if push == '' { '--load' } else { push } }} ${platform:+--platform "$platform"} "${args[@]}" -t {{ quote(tag) }} .
