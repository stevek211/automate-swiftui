#!/bin/sh
# Checks what alerts may say, and that a saved file that can't be read is never lost. No network, no simulator.
set -e
cd "$(dirname "$0")"
app="../../claude automate"
out="$(mktemp -d)"
trap 'rm -rf "$out"' EXIT
swiftc -o "$out/alert-tests" main.swift "$app/Services/AlertText.swift" "$app/Services/SavedFile.swift"
"$out/alert-tests"
