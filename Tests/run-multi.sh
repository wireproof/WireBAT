#!/bin/bash
set -euo pipefail
src="$(cd "$(dirname "$0")/.." && pwd)"
cd "${1:?pass a test scratch directory}"
{
 cat "$src/Tests/SimulatedBluetooth.txt" "$src/History.swift"
 sed -n "/^struct PacketTrack/,/^}/p" "$src/Diagnostics.swift"
 sed -n "/^final class FieldLog:/,/^}/p" "$src/Diagnostics.swift" | sed "s/URL.applicationSupportDirectory/sandboxRoot/g"
 sed -n '/^enum Brand:/,/^private struct SessionStatus:/{ /^private struct SessionStatus:/!p; }' "$src/WireBAT.swift"
 sed '/^import/d' "$src/Fleet.swift"
 sed -n '/^final class Radio:/,$p' "$src/WireBAT.swift"
 cat "$src/Tests/main.swift" "$src/Tests/MultiSession.txt"
} | sed 's/URL.applicationSupportDirectory/sandboxRoot/g;s/UserDefaults.standard/prefs/g;s/BatteryLog()/BatteryLog(root:sandboxRoot)/g;s/FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first/Optional(sandboxRoot)/g' > multi.swift
swift -module-cache-path "$PWD/modules" multi.swift
