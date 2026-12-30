set working-directory := '..'

[default]
[private]
list:
    @{{ just_executable() }} --justfile {{ justfile() }} --list deps

# Update and commit pinned versions, one commit each: alpine, trivy, busybox, go, acfs, rustic, all
mod update 'deps/update.just'
