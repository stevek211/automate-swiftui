#!/bin/zsh
# Double-click to start looking up new cars for the dev version of the app. Close the window to stop.
cd "$(dirname "$0")"
exec ~/.cache/codex-runtimes/codex-primary-runtime/dependencies/python/bin/python3 -u lookup_service.py
