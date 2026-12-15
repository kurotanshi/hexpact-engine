#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

mkdir -p build
stage=$(mktemp -d "$PWD/build/export.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
theme=$(python3 tools/theme_pack.py "$@" "$stage")
output="$PWD/build"
app=$(sed -n 's|^config/name="\(.*\)"$|\1|p' project.godot | tr -d ' ')
base=$(sed -n 's/^base="\(.*\)"$/\1/p' project.godot)
if [[ "$theme" != "${base:-demo}" ]]; then
    output="$output/$theme"
    app="$theme"
fi
mkdir -p "$output"/{windows,macos,linux,web}
echo "Theme $theme"
# The web build is paused (no audio yet); WITH_WEB=1 still exports it.
WITH_WEB="${WITH_WEB:-0}"
touch build/.gdignore

# Godot can report errors while still returning zero.
run_godot() {
    local log="$output/$1.log"
    shift
    if ! godot --headless --path "$stage" "$@" >"$log" 2>&1; then
        tail -60 "$log" >&2
        return 1
    fi
    # A sandboxed macOS editor can lack Keychain access even for offline exports.
    awk '
        /^ERROR: Condition "ret != noErr" is true\. Returning: ""$/ {
            print
            if (getline > 0 && /at: get_system_ca_certificates /) { print; next }
            failed = 1
        }
        /ERROR:/ { print; failed = 1 }
        END { exit failed }
    ' "$log" >&2
}

export_release() {
    echo "Exporting $2"
    run_godot "$1" --export-release "$2" "$output/$1/$3"
    du -sh "$output/$1"
}

run_godot import --import
export_release windows "Windows Desktop" "$app.exe"
export_release macos macOS "$app.app"
export_release linux Linux "$app.x86_64"
if [[ "$WITH_WEB" == 1 ]]; then
    export_release web Web index.html
fi

cd "$output"
files=(windows/"$app".{exe,pck} linux/"$app".{x86_64,pck}
    macos/"$app.app"/Contents/MacOS/*)
if [[ "$WITH_WEB" == 1 ]]; then
    files+=(web/index.{html,wasm,pck})
fi
for file in "${files[@]}"; do
    if [[ ! -s "$file" ]]; then
        echo "Missing or empty export: $file" >&2
        exit 1
    fi
done
