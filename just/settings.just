# yq expression: every version in build.yaml as a <COMPONENT>_VERSION=<version> build arg
build_args := '.versions | to_entries | .[] | (.key | upcase) + "_VERSION=" + .value'
