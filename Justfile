[default]
_list:
    @{{ just_executable() }} --list

# Build images: image [tag] [--push] [--platform linux/arm64]
[group('build')]
mod build 'just/build.just'

# Check built images: image [tag], docker-socket [tag]
[group('checks')]
mod test 'just/test.just'

# Manage pinned versions: update {alpine|trivy|busybox|go|acfs|rustic|all}
[group('dependencies')]
mod deps 'just/deps.just'

# Generate files from build.yaml: manifest
[group('generation')]
mod generate 'just/generate.just'

# Mirror upstream artifacts: trivy [--dry-run]
[group('release')]
mod mirror 'just/mirror.just'

# Release: image [version] [--patch|--minor|--major] [--test], config [github-output]
[group('release')]
mod release 'just/release.just'
