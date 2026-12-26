# WireBAT

Private Bluetooth battery console for iPhone with a companion Watch target. Open WireBAT.xcodeproj in Xcode. The iPhone target requires iOS 17 or later.

## Test build 0.13.0 (24)

Redodo discharge and power reserve tiles appear below the indicators. Tap a tile to reveal cancel and confirm for 12 seconds. Both commands require confirmation, a matching reply and refreshed status. Simulated command tests passed. Live control validation is pending. Emergency Override shows status and requires the Redodo app for operation. Epoch controls are informational.

History uses positive values for charging and negative values for discharging. With four cells and a 100 A setting the axes span ±100 A and ±1400 W. Background sampling depends on iOS.

## Testing

Run Tests/run-multi.sh with bash and an empty scratch directory as its argument for Bluetooth simulations. Compile History.swift and Tests/HistoryTests.swift together with swiftc for the history tests. Neither suite needs a battery.

Emergency discharge replies are tracked separately from discharge enable. The dashboard reports measured output before and after a matching cutoff and recovery sequence. No emergency command is transmitted.

## Passive Redodo capture · schema 1

In Diagnostics turn on Capture mode for a saved Redodo pack. For a fully passive session arm it while disconnected, then connect. Switching on during a normal connection cannot recall requests already sent. The per-pack preference survives reconnection and restart. Other packs remain independent. Turning capture off disconnects that pack. Share completed JSONL files from Diagnostics.

WireBAT uses CoreBluetooth subscriptions, which let iOS configure notification descriptors. No value writes or polls are issued for the captured pack. The system may deliver no status data if a controller only replies to polling. This does not intercept another app's traffic. Both notify and indicate properties can be present. Apple chooses the subscription mechanism.

Each observed value callback produces one line. UTC timestamp, sequence, characteristic uuid, service_uuid, connection-local channel, direction, delivery properties and length identify the observation. Numeric ATT handle is null on iOS. The payload_hex field contains space-separated uppercase hex or XX for masked bytes. Only validated battery measurements and status fields are retained. Unknown formats, unverified fragments and identifying fields are masked before serialization. Names, serials and peripheral IDs are excluded. No raw fallback. Files roll at 8 MiB.

Before and after objects contain output_v and sample_time or null when unavailable. A valid reassembled status updates the live display on its final callback. Other notifications retain the prior reading. updated_dashboard means a status was decoded, not that voltage changed or the callback caused a physical change. Sample times can be older than the callback.
