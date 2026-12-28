# WireBAT

**Bluetooth battery monitoring for iPhone and Apple Watch**<br>
iOS 17+ · watchOS 10+ · 0.19.80 (115)

WireBAT connects directly to nearby batteries over Bluetooth. Check how much power is coming in, see which ports are drawing it, and compare the latest reading with your history. No cloud account is required.

[**Download the unsigned IPA**](https://github.com/wireproof/WireBAT/releases/download/v0.19.80/WireBAT-0.19.80-115-unsigned.ipa) · [Release notes and SHA-256 checksum](https://github.com/wireproof/WireBAT/releases/tag/v0.19.80)

For personal use. Sign the app and its embedded targets with your own provisioning profiles before installation.

![Anker SOLIX C300 with AC and DC controls, six port readings and a charge history chart](docs/screenshots/anker-landscape.jpg)

[Dashboard gallery](#dashboard-gallery) · [Getting started](#getting-started) · [Build history](CHANGELOG.md) · [Testing and Bluetooth profiles](docs/technical-notes.md)

## Battery display

Open the selected battery’s settings and choose **Battery Display**. Horizontal defaults to **110%**, Circle to **105%**, and Cells to **100%**. Each layout remembers its own size per battery. Select **Circle** to preview and adjust **Ring Width** from 6 to 18 points.

## Getting started

1. Tap **+ → Add Battery** and choose the profile that matches your hardware. For the Anker profile, use the three-outlet SOLIX C300 AC (A1722).
2. Allow Bluetooth access and select your battery. Check the connection label and timestamp before relying on a reading.
3. Swipe between batteries or tap the page dots. With **Swipe to History** enabled, swipe left on the gauge to see the chart and right to return.
4. Open **Settings → Battery Display** to choose a gauge, adjust its size, or preview temperature and charging effects.

## Dashboard gallery

On iPhone 13 mini, 15 Pro and 15 Pro Max, rotate to landscape to put the gauge and controls beside the readings. In portrait, the readings sit below the gauge. Choose Circle or Horizontal in each battery’s settings. The Duo keeps its separate cover and inside layouts.

The iPhone 13 mini and 15 Pro simulator checks used saved readings in both orientations. A gray gauge shows the last reading while disconnected.

| Redodo Deep Cycle | Anker SOLIX C300 AC |
| --- | --- |
| ![Connected Redodo at 99% with Discharge and Reserve on](docs/screenshots/redodo-connected-portrait.jpg) | ![Anker with input and output wattage and all six ports](docs/screenshots/anker-portrait.jpg) |
| Check balance, BMS status, cell voltage and self-heating. | Compare total input and output with USB, solar and AC readings. |

### Cell voltages and history

In landscape, scroll the two columns independently to compare individual cells with the charge chart. The four cells below each read **3.336 V**, giving a spread of **0 mV**.

| Pack overview | Cell detail and 15-minute history |
| --- | --- |
| ![Redodo gauge beside nine pack metrics and charge history](docs/screenshots/redodo-connected-landscape.jpg) | ![Four balanced cells beside a steady 99% charge chart](docs/screenshots/redodo-cells-history.jpg) |

<details>
<summary>Portrait detail · see the 3 mV difference between cells</summary>

The lowest reading is Cell 4 at 3.335 V. Cell 3 is highest at 3.338 V.

<img src="docs/screenshots/redodo-cells-portrait.jpg" alt="Redodo pack measurements and four cell voltages in portrait" width="420">

</details>

### Cover screen

| Redodo · connected | Anker · connected, outputs off |
| --- | --- |
| ![Redodo at 37°F with frost on the green gauge and both active controls visible](docs/screenshots/redodo-connected-cover.jpg) | ![Segmented Anker gauge with AC and DC controls](docs/screenshots/anker-cover.jpg) |

The compact layout leaves room for system indicators. Enable **Settings → Display → Extra Wide Cover Screen** to use more of the screen across all batteries.

![Cover screen in landscape with the Redodo gauge on the left and four indicators above the pack measurements on the right](docs/screenshots/redodo-connected-cover-landscape.jpg)

<details>
<summary>Saved readings · how the gauge changes while reconnecting</summary>

The gauge turns gray while the frost still reflects the last recorded temperature.

| Inside screen | Cover screen |
| --- | --- |
| ![Redodo reconnecting on the inside screen](docs/screenshots/redodo-portrait.jpg) | ![Saved 36°F reading on the cover screen](docs/screenshots/redodo-cover.jpg) |

![Saved Redodo measurements in landscape](docs/screenshots/redodo-landscape.jpg)

</details>

## Reading the display

- **Gray gauge** means the reading is offline or stale. Frost can remain visible from the last recorded temperature. Check the timestamp for its age.
- **Cell bars** show pack charge. The voltage beside each cell is the individual measurement.
- **History** shows the minimum, maximum and average for the selected range. Positive power means charging and negative power means discharging. iOS can pause background sampling.
- **Anker controls** show a soft tint when ready and a stronger tint when on. Tap an output to review the change, then confirm or cancel. Verify the result on the station.
- **Home Screen widgets** can show a ring or bar alongside readings or controls. Tap the widget background to open its battery.

## Building from source

Open `WireBAT.xcodeproj` in Xcode. Configure signing for the app, widgets, Watch app and complications with your development team. Widget sharing depends on matching Keychain access groups. If you sign with a different app identifier prefix, build from source and update both group prefixes in `WidgetData.swift` to match your entitlements. Use a physical device for Bluetooth testing. The project definition is in [project.yml](project.yml).

Build 99 passed 42 automated test groups. The simulations do not verify physical output switching. See the [technical notes](docs/technical-notes.md) for test commands, capture behavior and hardware validation limits.
