#!/bin/sh
# Compiles the app's real status rules with main.swift and runs the checks. No network, no simulator.
set -e
cd "$(dirname "$0")"
app="../../claude automate"
out="$(mktemp -d)"
trap 'rm -rf "$out"' EXIT
swiftc -o "$out/status-tests" main.swift "$app/Services/ServiceStatus.swift" "$app/Services/MaintenanceScheduleMath.swift" "$app/Services/ServicePlanBuilder.swift" \
  "$app/Models/MaintenanceItem.swift" "$app/Models/ServiceLog.swift" "$app/Models/ServicePlan.swift" "$app/Models/Vehicle.swift"
"$out/status-tests"
