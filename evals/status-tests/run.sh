#!/bin/sh
# Compiles the app's real status rules with main.swift and runs the checks. No network, no simulator.
set -e
cd "$(dirname "$0")"
app="../../claude automate"
out="$(mktemp -d)"
trap 'rm -rf "$out"' EXIT
# The server connection is replaced by Stubs.swift; the rest of the file is the app's own.
sed '/^import Supabase$/d' "$app/Services/CarScheduleService.swift" > "$out/CarScheduleService.swift"
swiftc -enable-bare-slash-regex -o "$out/status-tests" main.swift Stubs.swift "$out/CarScheduleService.swift" \
  "$app/Services/AIMaintenanceAnalyzer.swift" "$app/Services/ToyotaScheduleService.swift" "$app/Services/SupabaseConfig.swift" \
  "$app/Services/ReceiptParser.swift" "$app/Services/ServiceStatus.swift" "$app/Services/MaintenanceScheduleMath.swift" "$app/Services/ServicePlanBuilder.swift" \
  "$app/Models/MaintenanceItem.swift" "$app/Models/ServiceLog.swift" "$app/Models/ServicePlan.swift" "$app/Models/Vehicle.swift"
"$out/status-tests"
