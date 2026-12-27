# WireBAT

**Bluetooth battery monitoring for iPhone and Apple Watch**<br>
iOS 17+ · watchOS 10+ · 0.19.64 (99)

WireBAT connects directly to nearby batteries over Bluetooth. Check how much power is coming in, see which ports are drawing it, and compare the latest reading with your history. No cloud account is required.

[**Download the unsigned IPA**](https://github.com/wireproof/WireBAT/releases/download/v0.19.64/WireBAT-0.19.64-99-unsigned.ipa) · [Release notes and SHA-256 checksum](https://github.com/wireproof/WireBAT/releases/tag/v0.19.64)

For personal use. Sign the app and its embedded targets with your own provisioning profiles before installation.

![Anker SOLIX C300 with AC and DC controls, six port readings and a charge history chart](docs/screenshots/anker-landscape.jpg)

[Dashboard gallery](#dashboard-gallery) · [Getting started](#getting-started) · [Build history](CHANGELOG.md) · [Testing and Bluetooth profiles](docs/technical-notes.md)

## Getting started

1. Tap **+ → Add Battery** and choose the profile that matches your hardware. For the Anker profile, use the three-outlet SOLIX C300 AC (A1722).
2. Allow Bluetooth access and select your battery. Check the connection label and timestamp before relying on a reading.
3. Swipe between batteries or tap the page dots. With **Swipe to History** enabled, swipe left on the gauge to see the chart and right to return.
4. Open **Settings → Battery Display** to choose a gauge, adjust its size, or preview temperature and charging effects.

## Dashboard gallery

| Redodo Deep Cycle | Anker SOLIX C300 AC |
| --- | --- |
| ![Redodo with cold pack, four indicators and nine measurements](docs/screenshots/redodo-portrait.jpg) | ![Anker with input and output wattage and all six ports](docs/screenshots/anker-portrait.jpg) |
| Check cell balance, BMS status, temperature and individual voltages. | Compare total input and output with USB, solar and AC readings. |

### Cover screen

| Redodo · saved cold reading | Anker · connected, outputs off |
| --- | --- |
| ![Frost on the gray Redodo gauge while reconnecting](docs/screenshots/redodo-cover.jpg) | ![Segmented Anker gauge with AC and DC controls](docs/screenshots/anker-cover.jpg) |

The compact layout leaves room for system indicators. Enable **Settings → Display → Extra Wide Cover Screen** to use more of the screen across all batteries.

![Redodo landscape view with the battery at left and status indicators above pack statistics at right](docs/screenshots/redodo-landscape.jpg)

## Reading the display

- **Gray gauge** means the reading is offline or stale. Frost can remain visible from the last recorded temperature. Check the timestamp for its age.
- **Cell bars** show pack charge. The voltage beside each cell is the individual measurement.
- **History** shows the minimum, maximum and average for the selected range. Positive power means charging and negative power means discharging. iOS can pause background sampling.
- **Anker controls** show a soft tint when ready and a stronger tint when on. Tap an output to review the change, then confirm or cancel. Verify the result on the station.
- **Home Screen widgets** can show a ring or bar alongside readings or controls. Tap the widget background to open its battery.

## Building from source

Open `WireBAT.xcodeproj` in Xcode. Configure signing for the app, widgets, Watch app and complications with your development team. Use a physical device for Bluetooth testing. The project definition is in [project.yml](project.yml).

Build 99 passed 42 automated test groups. The simulations do not verify physical output switching. See the [technical notes](docs/technical-notes.md) for test commands, capture behavior and hardware validation limits.
