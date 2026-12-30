#!/bin/sh
# Reads receipts several ways and scores them against answers.json in the same folder.
#   compare/run.sh                  your receipts in ../private, on-phone readers only. Nothing leaves this Mac.
#   compare/run.sh --samples        the made-up receipts, to check the scoring itself
#   compare/run.sh --openai         also shows what an OpenAI run would send and cost, and stops there
#   compare/run.sh --openai --send  sends the pictures to OpenAI. Needs OPENAI_API_KEY in ../service.env. Stops at $1 in all.
# With --openai:
#   --setup gpt-6-luna,original,2400,low    model, picture detail, longest side in pixels, thinking. Repeat to compare several.
#                                           These are the ones the server uses. Straightening pages first was tried and didn't help.
#   --runs 3                                reads each visit three times, to see whether the answer changes
#   --only camry                            just the visits with that in their name
#   --pictures <folder>                     saves exactly what would be sent, to look at
set -e
cd "$(dirname "$0")"
app="../../../claude automate"
out="$(mktemp -d)"
trap 'rm -rf "$out"' EXIT
folder="../private"
if [ "$1" = "--samples" ]; then shift; folder="$out/samples"; mkdir "$folder"; ../run.sh "$folder" >/dev/null; fi
if [ -f ../service.env ]; then set -a; . ../service.env; set +a; fi
swiftc -suppress-warnings -target arm64-apple-macos26.2 -o "$out/compare" main.swift openai.swift "$app"/Services/Receipt*.swift
"$out/compare" "$folder" "$@"
