# WireBAT

Private Bluetooth battery console for iPhone with a companion Watch target. Open WireBAT.xcodeproj in Xcode. The iPhone target requires iOS 17 or later.

## Test build 0.12.1 (22)

Redodo discharge and power reserve tiles appear below the indicators. Tap a tile to reveal cancel and confirm for 12 seconds. Both commands require confirmation, a matching reply and refreshed status. Simulated command tests passed. Live control validation is pending. Emergency Override shows status and requires the Redodo app for operation. Epoch controls are informational.

History uses positive values for charging and negative values for discharging. With four cells and a 100 A setting the axes span ±100 A and ±1400 W. Background sampling depends on iOS.

## Testing

Run Tests/run-multi.sh with bash and an empty scratch directory as its argument for Bluetooth simulations. Compile History.swift and Tests/HistoryTests.swift together with swiftc for the history tests. Neither suite needs a battery.

Emergency discharge replies are tracked separately from discharge enable. The dashboard reports measured output before and after a matching cutoff and recovery sequence. No emergency command is transmitted.
