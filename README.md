# WireBAT

Private Bluetooth battery console for iPhone with a companion Watch target. Open WireBAT.xcodeproj in Xcode. The iPhone target requires iOS 17 or later.

## Test build 0.19.7 (42)

C300 power outputs confirm inside each tile. Light levels, screen power, brightness and timeout use direct buttons. SOS requires confirmation. Recording and refresh are in battery settings. Page dots show the selected battery.

## Earlier test notes (41)

Wake requests ordinary discharge enable after confirmation. Once the controller acknowledges and reports enabled output, WireBAT requests two additional refreshes observed in Bluetooth traffic. Their exact purpose and the association with the manufacturer’s main switch remain unverified. Ordinary Discharge On omits these refreshes.

## Earlier test notes (25)

Redodo discharge and power reserve tiles appear below the indicators. Tap a tile to reveal cancel and confirm for 12 seconds. Both commands require confirmation, a matching reply and refreshed status. Simulated command tests passed. Live control validation is pending. Emergency Discharge requires a second cutoff reading and explicit confirmation within 12 seconds. Epoch controls are informational.

History uses positive values for charging and negative values for discharging. With four cells and a 100 A setting the axes span ±100 A and ±1400 W. Background sampling depends on iOS.

## Testing

Run Tests/run-multi.sh with bash and an empty scratch directory as its argument for Bluetooth simulations. Compile History.swift and Tests/HistoryTests.swift together with swiftc for the history tests. Neither suite needs a battery.

Emergency discharge replies are tracked separately from discharge enable. The dashboard reports measured output before and after a matching cutoff and recovery sequence. The Duo test limits requests to R-12100DBHA90 firmware 6.1.2 with the observed cutoff flags, output below 2 V, zero reported current and clear decoded faults. The voltage, cell and temperature bounds are conservative test assumptions. They cannot prove external loads are disconnected. No automatic retries.

## Passive Redodo capture · schema 1

In Diagnostics turn on Capture mode for a saved Redodo pack. For a fully passive session arm it while disconnected, then connect. Switching on during a normal connection cannot recall requests already sent. The per-pack preference survives reconnection and restart. Other packs remain independent. Turning capture off disconnects that pack. Share completed JSONL files from Diagnostics.

WireBAT uses CoreBluetooth subscriptions, which let iOS configure notification descriptors. No value writes or polls are issued for the captured pack. The system may deliver no status data if a controller only replies to polling. This does not intercept another app's traffic. Both notify and indicate properties can be present. Apple chooses the subscription mechanism.

Each observed value callback produces one line. UTC timestamp, sequence, characteristic uuid, service_uuid, connection-local channel, direction, delivery properties and length identify the observation. Numeric ATT handle is null on iOS. The payload_hex field contains space-separated uppercase hex or XX for masked bytes. Only validated battery measurements and status fields are retained. Unknown formats, unverified fragments and identifying fields are masked before serialization. Names, serials and peripheral IDs are excluded. No raw fallback. Files roll at 8 MiB.

Before and after objects contain output_v and sample_time or null when unavailable. A valid reassembled status updates the live display on its final callback. Other notifications retain the prior reading. updated_dashboard means a status was decoded, not that voltage changed or the callback caused a physical change. Sample times can be older than the callback.

## SOLIX C300 AC · A1722 test profile

Choose Add Battery → Anker C300 AC. Connect only to the three-outlet model. The first test targets the plain opening with P-256 negotiation. Other session types are unsupported. Identification relies on Bluetooth name and live AC and DC fields. A missing match keeps controls unavailable. Screen settings require visual verification on the unit. Use Anker for device timeout and AC recharge limits.

The dashboard plots charge and each measured port in the existing history store. Internal voltage and current fields in station history are unused placeholders. Charts use station telemetry only. Older hours show the final sample retained by history. A five-second refresh is requested while active. The system can pause background polling.

Interoperability references include Anker 3.27.0 A172X device and command symbols and https://github.com/flip-dots/SolixBLE (protocols, constructs, devices/c300.py and tests/devices/c300.py). Hardware validation pending. Redodo's dashboard switch controls the local Bluetooth connection.
