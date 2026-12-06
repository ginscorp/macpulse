# MacPulse

[Русский](README.ru.md)

![Native menu bar panels for CPU, memory, battery and network activity.](docs/assets/hero-en.png)

[Build locally](#build-locally) · [Screenshots](#screenshots) · [Source release](https://github.com/ginscorp/macpulse/releases/tag/v0.1.10-build.52)

MacPulse is a native macOS menu bar monitor for processor, memory, disks, battery and network. Version **0.1.10 (build 52)** can detect the active Wi-Fi or Ethernet interface automatically and also supports manual selection. It uses Swift, AppKit, SwiftUI, Objective-C and C.

## Features

- Read processor, memory, disk, temperature and battery metrics from the menu bar.
- Open dedicated panels for short histories and underlying measurements.
- Detect the active network interface automatically or choose one manually.

## Build locally

On Apple silicon with macOS 14+ and Xcode command line tools, build into a new directory:

```sh
python3 tools/build.py /tmp/macpulse-local-build
open /tmp/macpulse-local-build/MacPulse.app
```

The build produces a locally signed app. The public release provides source archives. Public IP lookup can contact ipwho.is. macOS may ask for location permission to show local Wi-Fi network identifiers. Measurements depend on hardware and system support. The local build has no Apple notarization.

## Screenshots

Visuals show the real interface using synthetic data.

<table>
<tr>
<td align="center" width="50%"><strong>CPU and GPU activity</strong><br><br><a href="docs/assets/cpu.png"><img src="docs/assets/cpu.png" width="360" alt="CPU and GPU activity"></a></td>
<td align="center" width="50%"><strong>Battery status and charging</strong><br><br><a href="docs/assets/battery.png"><img src="docs/assets/battery.png" width="360" alt="Battery status and charging"></a></td>
</tr>
<tr>
<td align="center" width="50%"><strong>Memory usage and pressure</strong><br><br><a href="docs/assets/memory.png"><img src="docs/assets/memory.png" width="360" alt="Memory usage and pressure"></a></td>
<td align="center" width="50%"><strong>Traffic and interface selection</strong><br><br><a href="docs/assets/network.png"><img src="docs/assets/network.png" width="360" alt="Traffic and interface selection"></a></td>
</tr>
</table>

## License and contributions

[MIT license](LICENSE) · [Third-party notices](THIRD_PARTY_NOTICES.md) · [AGENTS.md](AGENTS.md)
