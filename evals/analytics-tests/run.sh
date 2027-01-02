#!/bin/sh
# Checks what the app tells Amplitude, and that docs/analytics.md lists every event. No network, no simulator.
set -e
cd "$(dirname "$0")"
app="../../claude automate"
grep -o '("[A-Z][A-Za-z ]*", ' "$app/Services/AnalyticsEvent.swift" | cut -d'"' -f2 | while read -r name; do
  grep -qF "**$name**" ../../docs/analytics.md || { echo "docs/analytics.md doesn't list $name"; exit 1; }
done
out="$(mktemp -d)"
swiftc -enable-bare-slash-regex -o "$out/analytics-tests" main.swift "$app/Services/AnalyticsEvent.swift" "$app/Services/AlertText.swift" \
  "$app/Models/Vehicle.swift" "$app/Models/ServicePlan.swift" "$app/Models/ServiceLog.swift" "$app/Models/MaintenanceItem.swift"
"$out/analytics-tests"
