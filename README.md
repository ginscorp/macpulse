# MacPulse

[Русский](README.ru.md) · **0.1.10 · build 61** · Apple silicon · macOS 14+

See CPU, memory, disk activity, network traffic, temperatures and battery life in the Mac menu bar.

- Read download and upload speeds in Mbit/s and MB/s. Compare peaks with a 30-second sample of existing traffic.
- Switch between speed and total bytes for each physical drive. Check ATA SMART on demand where the drive and bridge support it.
- Compare total time on battery with time awake. Reorder panels, switch themes or choose a compact overview.

<p align="center"><a href="docs/assets/hero-en.png"><img src="docs/assets/hero-en.png" width="346" alt="Overview"></a></p>

## Build and run

The release contains source code. Install Python 3 and Xcode Command Line Tools. From the extracted source directory, choose an unused output path.

```sh
python3 tools/build.py /tmp/macpulse-61
open /tmp/macpulse-61/MacPulse.app
```

The script compiles Swift, Objective-C and C, signs the app locally and verifies the signature. No Apple notarization. Click the waveform in the menu bar. Press Esc to return from a detail panel.

## Compare with a speed test

In Network, select the primary connection and start the 30-second sample. Wait for the first reading, then run your test. You can close the menu. The sample includes LAN traffic and idle time through the first reading at or after 30 seconds. Compare the download and upload peaks separately.

## Privacy and hardware

Public IP lookup is on by default. While the menu is open, it can contact ipwho.is, which sees your IP. Disable it in Settings. Showing Wi-Fi names and BSSID may require location permission. History stays in memory. Sensor support varies and SMART queries may wake a sleeping drive.

## Panels

Real views with synthetic readings. Select an image for full size.

<table>
<tr><td width="50%" valign="top"><strong>Network speed and peaks</strong><br><br><a href="docs/assets/network.png"><img src="docs/assets/network.png" width="356" alt="Network speed and peaks"></a></td><td width="50%" valign="top"><strong>Physical drives</strong><br><br><a href="docs/assets/disks.png"><img src="docs/assets/disks.png" width="356" alt="Physical drives"></a></td></tr>
<tr><td width="50%" valign="top"><strong>Battery</strong><br><br><a href="docs/assets/battery.png"><img src="docs/assets/battery.png" width="356" alt="Battery"></a></td><td width="50%" valign="top"><strong>CPU and GPU</strong><br><br><a href="docs/assets/cpu.png"><img src="docs/assets/cpu.png" width="356" alt="CPU and GPU"></a></td></tr>
</table>

[Memory](docs/assets/memory.png) · [MIT](LICENSE) · [Stats](THIRD_PARTY_NOTICES.md) · [AGENTS.md](AGENTS.md)
