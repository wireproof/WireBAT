# WireBAT

Private Bluetooth battery console for iPhone with a companion Watch target. Open WireBAT.xcodeproj in Xcode. The iPhone target requires iOS 17 or later.

## Test build 0.19.45 (80)

Spread frost from left to right for both Solid and Bars in the horizontal display.


## Test build 0.19.44 (79)

Place Discharge above Wake in the Redodo dashboard and widget.

## Test build 0.19.43 (78)

Use the same connection card dimensions for every battery brand and connection state.

## Test build 0.19.42 (77)

Give the Anker connection card and output buttons more room with a compact wattage column.

## Test build 0.19.41 (76)

Center Anker watt readings beside the AC and DC controls.

## Test build 0.19.40 (75)

Preview standby, charging and discharging in Battery Display.

## Test build 0.19.39 (74)

Spread frost over the entire gauge. Defrost softens the texture. Size the four cells with the dial.

## Test build 0.19.38 (73)

Keep ice on the charge fill and thaw toward the bottom or zero mark without cycling back to full frost.

## Test build 0.19.37 (72)

Preview frost and defrost with local temperature and charging controls in Battery Display.


## Test build 0.19.36 (71)

Configurable widget layouts, battery links, cover spacing, swipe handling and temperature-based frost and thaw.


## Test build 0.19.35 (70)

Use a consistent live elapsed timer for widget reading age.


## Test build 0.19.34 (69)

Center the last reading age under the four statistics in Charge Dial and Battery Tiles.


## Test build 0.19.33 (68)

Centered Redodo widget percentage and added reading age beneath the controls.


## Test build 0.19.32 (67)

Smaller Redodo widget labels and symbols with more room around the text.


## Test build 0.19.31 (66)

Redodo widget matches the dashboard grid and opens Wake confirmation for the selected battery.


## Test build 0.19.30 (65)

Redodo Wake, Reserve, Discharge and Emergency Discharge share the two-by-two dashboard grid.


## Test build 0.19.29 (64)

Independent connection card, state-aware buttons, gear clearance and per-battery icon sizing.


## Test build 0.19.28 (63)

Connection card output controls and unified chart menus.


## Test build 0.19.27 (62)

Single-line WireBAT title centered vertically beside the battery icon.


## Test build 0.19.26 (61)

Two-line connection status with a tappable reconnect prompt.


## Test build 0.19.25 (60)

Gauge-sized swipe charts and compact cover spacing with status rail clearance.


## Test build 0.19.24 (59)

Interactive battery paging, unified scrolling cover dashboard, native status controls and wireless icon connection actions.


## Test build 0.19.23 (58)

Scrolling connection card, glass status rail, interactive History swipes, tappable battery selectors and compact charging details.


## Test build 0.19.22 (57)

Animated swipes, equal-height battery and History cards, centered page indicators, reduced bottom spacing and nine Redodo metrics.


## Test build 0.19.21 (56)

Single selected dashboard, larger gauges, per-battery Swipe to History, landscape charts first and three-column Redodo metrics.


## Test build 0.19.20 (55)

Explicit full-width page sizing, pinned header gap, two-column cells and taller horizontal gauges with left-to-right charging.


## Test build 0.19.19 (54)

Full-width cover dashboard, cooler accents, bottom-up horizontal gauges, branching Lightning and gray offline cells.


## Test build 0.19.18 (53)

Each battery saves its layout, horizontal fill and animation. Cells shows one liquid icon per reported cell, with pack charge, a larger runtime and green voltage bars below the graph. Circle and Horizontal retain the detailed cell tiles. Lightning now uses branching arcs.

## Earlier test notes (52)

Per-battery display and motion options, temperature colors and animated liquid cell icons. Charge colors on iPhone and Watch change below 40% and at 20%. The four-cell dashboard graphic represents total charge.

## Earlier test notes (51)

Pinned cover-screen connection card and shorter station labels. Watch adds directional power and confirmed Redodo controls via the foreground iPhone app. Home Screen widgets add Charge Dial, Battery Tiles, station time estimates and Redodo shortcuts to confirmation screens.

## Earlier test notes (50)

Choose a saved battery independently for each Home Screen widget, Lock Screen widget or Watch complication. Open WireBAT on iPhone first to refresh the list. Leave the battery blank to follow the iPhone selection. The Watch app receives snapshots from its paired iPhone.

Wide landscape dashboards put controls on the left and readings and graphs on the right. Each side scrolls independently.

## Earlier test notes (49)

Larger charge rings with a stacked date and time at lower left and temperature at lower right. Runtime estimates display without a prefix.

## Earlier test notes (48)

Dashboard rings animate with measured load. Below 40% the ring turns yellow, and at 20% or less it turns red. Saved readings stay gray. Redodo discharge above 100 A triggers an animated surge ring based on the latest sample. Brief peaks can fall between readings. Redodo heating estimates use ≈ and the dashboard shows Balance, BMS, Cells and Self-heating.

## Earlier test notes (47)

Connection messages align with the wireless icon and use shorter error labels. Redodo settings include a per-battery self-heating estimate. Possible means the temperature and net charge current match the configured range. Only the BMS controls heating.

## Earlier test notes (46)

The centered charge ring stands alone on every dashboard. Individual cell cards retain their battery graphics.

## Earlier test notes (45)

Battery icons fill from the bottom with pack charge. History shows larger Min, Max and Avg values across the card. Controller flags are in battery settings.

## Earlier test notes (44)

Redodo, Epoch and Anker share a battery icon beside the charge dial. Cell cards show measured voltage alongside the overall pack percentage.

## Earlier test notes (43)

C300 adds a three-column port display, remaining time and AC charging limit controls pending hardware verification. Command messages distinguish sending from confirmation.

## Earlier test notes (42)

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

Choose Add Battery → Anker C300 AC. Connect only to the three-outlet model. The first test targets the plain opening with P-256 negotiation. Other session types are unsupported. Identification relies on Bluetooth name and live AC and DC fields. A missing match keeps controls unavailable. Screen settings require visual verification on the unit. Use Anker for device timeout. Battery Settings offers 100, 200, 300 and 330 W AC limits only when the live station reports a recognized limit. Confirm each change and check the result on the station. The candidate Bluetooth write uses the A1722 field mapping from [anker-solix-api](https://github.com/thomluther/anker-solix-api/blob/main/src/anker_solix_api/mqttmap.py). The mapping comes from MQTT and needs Bluetooth hardware validation. WireBAT uses Bluetooth only.

The charge dial shows fresh station estimates for time left or time to full. The dashboard plots charge and each measured port, including AC input and AC output, in the existing history store. Internal voltage and current fields in station history are unused placeholders. Charts use station telemetry only. Older hours show the final sample retained by history. A five-second refresh is requested while active. The system can pause background polling.

Interoperability references include Anker 3.27.0 A172X device and command symbols and https://github.com/flip-dots/SolixBLE (protocols, constructs, devices/c300.py and tests/devices/c300.py). Hardware validation pending. Redodo's dashboard switch controls the local Bluetooth connection.
