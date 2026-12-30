set working-directory := '..'

[default]
[private]
list:
    @{{ just_executable() }} --justfile {{ justfile() }} --list mirror

# Copy the Trivy databases to every target in build.yaml (requires oras and a login to each registry)
[arg('dry_run', long='dry-run', value='true')]
[script('bash')]
trivy dry_run='':
    set -euo pipefail
    command -v oras >/dev/null || { echo 'oras is required (https://oras.land).' >&2; exit 1; }
    mirrors=$(yq -r '.mirrors[] | .source as $s | .tag as $t | .targets[] | $s + ":" + $t + " " + . + ":" + $t' build.yaml)
    failed=0
    while read -r src dst; do
        echo "==> $src -> $dst"
        upstream=$(oras resolve "$src")
        existing=$(oras resolve "$dst" 2>/dev/null || true)
        echo "    upstream: $upstream"
        echo "    mirror:   ${existing:-(does not exist yet)}"
        if [ "$existing" = "$upstream" ]; then
            echo '    result:   already in sync, skipping'
        elif [ -n '{{ dry_run }}' ]; then
            echo '    result:   dry run, skipping copy'
        else
            oras copy "$src" "$dst"
            mirrored=$(oras resolve "$dst")
            if [ "$mirrored" = "$upstream" ]; then
                echo "    result:   pushed $mirrored"
            else
                echo "    ERROR: mirrored digest $mirrored != upstream $upstream" >&2
                failed=1
            fi
        fi
    done <<<"$mirrors"
    exit "$failed"
