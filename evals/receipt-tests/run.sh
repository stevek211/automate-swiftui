#!/bin/sh
# Reads made-up receipts with the app's real reader and checks the answers. No network, no simulator.
# Pass a folder to also save the sample receipts there.
set -e
cd "$(dirname "$0")"
app="../../claude automate"
out="$(mktemp -d)"
trap 'rm -rf "$out"' EXIT
swiftc -suppress-warnings -target arm64-apple-macos26.2 -o "$out/receipt-tests" main.swift checks.swift service.swift status.swift "$app"/Services/Receipt*.swift
pids=""
for part in 0 1 2 3; do
  if [ $part = 0 ]; then PART=0 "$out/receipt-tests" "$@" & else PART=$part "$out/receipt-tests" & fi
  pids="$pids $!"
done
failed=0
for pid in $pids; do wait "$pid" || failed=1; done
if [ $failed = 0 ]; then echo "All passed"; else echo "Some checks failed"; exit 1; fi
