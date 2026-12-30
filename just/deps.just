set working-directory := '..'

[default]
[private]
list:
    @{{ just_executable() }} --justfile {{ justfile() }} --list deps

# Update pinned versions, checksums, and the manifest: alpine, trivy, busybox, go, acfs, all
mod update 'deps/update.just'
