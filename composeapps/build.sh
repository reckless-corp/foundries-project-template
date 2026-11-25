#!/usr/bin/env bash
set -euo pipefail

usage() {
    cat <<'EOF'
Usage: build.sh [OUT]

Build all compose app subdirectories into an offline composectl store at OUT.
OUT defaults to .build in this script's directory.
Directories without a docker-compose.yml are skipped.
No content is pushed to a registry. Base images may be downloaded.

Environment:
  ARCHS       Comma-separated architectures (default: amd64,arm64)
  COMPOSECTL  composectl executable supporting the build command
              (default: composectl on PATH)

Example:
  ./build.sh
  COMPOSECTL=/path/to/composectl ./build.sh /tmp/composeapps-store
EOF
}

die() {
    printf 'Error: %s\n' "$*" >&2
    exit 1
}

if [[ $# == 1 && ( $1 == --help || $1 == -h ) ]]; then
    usage
    exit 0
fi

if (( $# > 1 )); then
    usage >&2
    exit 2
fi

script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
out=${1:-$script_dir/.build}
composectl=${COMPOSECTL:-composectl}
archs=${ARCHS:-amd64,arm64}

[[ -n $out ]] || die "OUT must not be empty"

composectl=$(command -v -- "$composectl") || die "composectl executable not found"
[[ -x $composectl ]] || die "composectl is not executable: $composectl"

# Preserve a relative executable path when changing to the app directory below.
if [[ $composectl != /* ]]; then
    composectl=$PWD/$composectl
fi

app_dirs=()
apps=()
for app_dir in "$script_dir"/*/; do
    [[ -f $app_dir/docker-compose.yml ]] || continue
    app=${app_dir%/}
    app=${app##*/}
    # Directory names become local app repository names.
    [[ $app =~ ^[a-z0-9][a-z0-9_-]*$ ]] ||
        die "App directory must have a lowercase repository name: $app"
    apps+=("$app")
    app_dirs+=("$(cd -- "$app_dir" && pwd -P)")
done

(( ${#apps[@]} > 0 )) || die "No compose apps found in $script_dir"

mkdir -p -- "$out"
out=$(cd -- "$out" && pwd -P)
for app_dir in "${app_dirs[@]}"; do
    [[ $out != "$app_dir" && $out != "$app_dir/"* ]] ||
        die "OUT must be outside every app's build context: $app_dir"
done

for i in "${!apps[@]}"; do
    app=${apps[$i]}
    # The reference identifies the app in the store; composectl build never pushes it.
    ref="localhost/composeapps/$app:latest"
    printf 'Building %s (%s) into %s\n' "$ref" "$archs" "$out"

    (
        cd -- "${app_dirs[$i]}"
        "$composectl" --store "$out" build "$ref" "$archs" \
            --file docker-compose.yml \
            --digest-file "$out/$app.digest"
    )

    digest=$(cat -- "$out/$app.digest")
    printf 'App reference: %s@%s\n\n' "${ref%:*}" "$digest"
done
printf 'Offline app store: %s\n' "$out"
