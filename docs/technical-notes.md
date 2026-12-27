# Testing and Bluetooth profiles

## Testing

Run Tests/run-multi.sh with bash and an empty scratch directory as its argument for Bluetooth simulations. Compile History.swift and Tests/HistoryTests.swift together with swiftc for the history tests. Neither suite needs a battery.

Emergency discharge replies are tracked separately from discharge enable. The dashboard reports measured output before and after a matching cutoff and recovery sequence. The Duo test limits requests to R-12100DBHA90 firmware 6.1.2 with the observed cutoff flags, output below 2 V, zero reported current and clear decoded faults. The voltage, cell and temperature bounds are conservative test assumptions. They cannot prove external loads are disconnected. No automatic retries.

## Passive Redodo capture · schema 1

In Diagnostics turn on Capture mode for a saved Redodo pack. For a fully passive session arm it while disconnected, then connect. Switching on during a normal connection cannot recall requests already sent. The per-pack preference survives reconnection and restart. Other packs remain independent. Turning capture off disconnects that pack. Share completed JSONL files from Diagnostics.

WireBAT uses CoreBluetooth subscriptions, which let iOS configure notification descriptors. No value writes or polls are issued for the captured pack. The system may deliver no status data if a controller only replies to polling. This does not intercept another app's traffic. Both notify and indicate properties can be present. Apple chooses the subscription mechanism.

Each observed value callback produces one line. UTC timestamp, sequence, characteristic uuid, service_uuid, connection-local channel, direction, delivery properties and length identify the observation. Numeric ATT handle is null on iOS. The payload_hex field contains space-separated uppercase hex or XX for masked bytes. Only validated battery measurements and status fields are retained. Unknown formats, unverified fragments and identifying fields are masked before serialization. Names, serials and peripheral IDs are excluded. No raw fallback. Files roll at 8 MiB.

Before and after objects contain output_v and sample_time or null when unavailable. A valid reassembled status updates the live display on its final callback. Other notifications retain the prior reading. updated_dashboard means a status was decoded, not that voltage changed or the callback caused a physical change. Sample times can be older than the callback.

## SOLIX C300 AC · A1722 test profile

Choose Add Battery → Anker C300 AC. Connect only to the three-outlet model. The first test targets the plain opening with P-256 negotiation. Other session types are unsupported. Identification relies on Bluetooth name and live AC and DC fields. A missing match keeps controls unavailable. Screen settings require visual verification on the unit. Use Anker for device timeout. Battery Settings offers 100, 200, 300 and 330 W AC limits only when the live station reports a recognized limit. Confirm each change and check the result on the station. The candidate Bluetooth write uses the A1722 field mapping from [anker-solix-api](https://github.com/thomluther/anker-solix-api/blob/main/src/anker_solix_api/mqttmap.py). The mapping comes from MQTT and needs Bluetooth hardware validation. WireBAT uses Bluetooth only.

The charge dial shows fresh station estimates for time left or time to full. The dashboard plots charge and each measured port, including AC input and AC output, in the existing history store. Internal voltage and current fields in station history are unused placeholders. Charts use station telemetry only. Older hours show the final sample retained by history. A five-second refresh is requested while active. The system can pause background polling.

Interoperability references include Anker 3.27.0 A172X device and command symbols and https://github.com/flip-dots/SolixBLE (protocols, constructs, devices/c300.py and tests/devices/c300.py). Hardware validation pending. Redodo's dashboard switch controls the local Bluetooth connection.
