import 'settings.just'

set working-directory := '..'

[default]
[private]
list:
    @{{ just_executable() }} --justfile {{ justfile() }} --list release

# The bump comes from the conventional commits since the latest tag: feat -> minor, anything else -> patch.
# --patch, --minor, --major, or an explicit version overrides it. Pushing the tag starts the
# Depot workflow, which tests, publishes, and signs the image.

# Release the image: image [version] [--patch|--minor|--major] [--test]. --test only previews.
[arg('version', pattern='(v?[0-9]+\.[0-9]+\.[0-9]+)?')]
[arg('major', long, value='major')]
[arg('minor', long, value='minor')]
[arg('patch', long, value='patch')]
[arg('test', long, value='true')]
[script('bash')]
image version='' patch='' minor='' major='' test='':
    set -euo pipefail
    git cliff --version &>/dev/null || { echo 'git-cliff is required (https://git-cliff.org).' >&2; exit 1; }
    git fetch --quiet --tags origin main
    if [ -z '{{ test }}' ]; then
        if [ "$(git branch --show-current)" != main ] || [ -n "$(git status --porcelain)" ] ||
            ! git merge-base --is-ancestor origin/main HEAD; then
            echo 'Release from an up-to-date main branch with no uncommitted changes, or preview with --test.' >&2
            exit 1
        fi
    fi

    latest=$(git tag -l 'v[0-9]*' --sort=-v:refname | head -n1)
    version='{{ trim_start_match(version, 'v') }}'
    bump='{{ patch + minor + major }}'
    if [ -n "$version" ] && [ -n "$bump" ]; then
        echo 'An explicit version cannot be combined with a bump flag.' >&2
        exit 1
    fi
    if [ -z "$version" ]; then
        if [ -z "$bump" ]; then
            subjects=$(git log --no-merges --format=%s "$latest..HEAD")
            if [ -z "$subjects" ]; then
                echo "No commits since $latest. Nothing to release."
                exit 0
            fi
            bump=patch
            if grep -Eq '^feat(\([^)]+\))?!?: ' <<<"$subjects"; then bump=minor; fi
        fi
        IFS=. read -r x y z <<<"${latest#v}"
        case "$bump" in
            major) version="$((x + 1)).0.0" ;;
            minor) version="$x.$((y + 1)).0" ;;
            patch) version="$x.$y.$((z + 1))" ;;
            *) echo 'Use only one of --patch, --minor, and --major.' >&2; exit 1 ;;
        esac
    fi
    tag="v$version"
    if git rev-parse -q --verify "refs/tags/$tag" >/dev/null; then
        echo "Tag $tag already exists." >&2
        exit 1
    fi

    token=$(gh auth token)
    notes=$(GITHUB_TOKEN="$token" git cliff --unreleased --tag "$tag")
    printf 'Release %s -> %s\n\n%s\n\n' "$latest" "$tag" "$notes"
    if [ -n '{{ test }}' ]; then
        echo 'Preview only; nothing was changed.'
        exit 0
    fi
    read -rp "Commit, tag, and push $tag? This publishes the image. (y/n) " confirm
    [ "$confirm" = y ] || { echo 'Release canceled.' >&2; exit 1; }

    {{ just_executable() }} generate manifest
    changelog=$(cat CHANGELOG.md 2>/dev/null || true)
    printf '%s\n' "$notes" ${changelog:+'' "$changelog"} > CHANGELOG.md
    git add CHANGELOG.md checksums/manifest.md
    git commit -m "release: $version"
    git tag -a "$tag" -m "$tag"
    # Push the tag separately so the publish workflow sees a tag push.
    git push origin main
    git push origin "$tag"
    gh release create "$tag" --verify-tag --title "$tag" --notes "$(tail -n +2 <<<"$notes")"

# Print the workflow inputs from build.yaml; pass github-output to export them
[script('bash')]
config mode='':
    set -euo pipefail
    # GitHub's attestations need index.docker.io as the Docker Hub subject.
    config=$(yq -r '
        "platform=" + .platforms.validate,
        "tag=" + .image.ci_tag,
        "platforms=" + (.platforms.publish | join(",")),
        "images<<EOF", .image.targets[], "EOF",
        "build_args<<EOF", ({{ build_args }}), "EOF",
        "image=" + .image.name,
        "windows=" + (.platforms.windows | join(",")),
        "all_platforms=" + (.platforms.publish + .platforms.windows | join(",")),
        "rustic_platforms=" + (.rustic.platforms + .platforms.windows | join(",")),
        "rustic_images<<EOF", .rustic.targets[], "EOF",
        "rustic_version=v" + .versions.rustic,
        "rustic_tags<<EOF", (.rustic.targets[] + (":v" + .versions.rustic, ":latest")), "EOF",
        "rustic_ghcr_subject=" + (.rustic.targets[] | select(test("^ghcr[.]io/"))),
        "rustic_hub_subject=index.docker.io/" + (.rustic.targets[] | select(test("^docker[.]io/")) | sub("^docker[.]io/"; "")),
        "ghcr_subject=" + (.image.targets[] | select(test("^ghcr[.]io/"))),
        "hub_subject=index.docker.io/" + (.image.targets[] | select(test("^docker[.]io/")) | sub("^docker[.]io/"; ""))
    ' build.yaml)
    echo "$config"
    if [ '{{ mode }}' = 'github-output' ]; then
        echo "$config" >> "${GITHUB_OUTPUT:?GITHUB_OUTPUT is not set}"
    fi
