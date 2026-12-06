# MacPulse

[Русский](README.ru.md)

MacPulse is a native macOS menu bar monitor for processor, memory, disks, battery and network. Version **0.1.10 (build 52)** can detect the active Wi-Fi or Ethernet interface automatically and also supports manual selection. It uses Swift, AppKit, SwiftUI, Objective-C and C.

## Build locally

On Apple silicon with macOS 14+ and Xcode command line tools, build into a new directory:

```sh
python3 tools/build.py /tmp/macpulse-local-build
open /tmp/macpulse-local-build/MacPulse.app
```

The build produces a locally signed app. The public release provides source archives. Public IP lookup can contact ipwho.is. macOS may ask for location permission to show local Wi-Fi network identifiers. Measurements depend on hardware and system support. The local build has no Apple notarization.

[MIT license](LICENSE) · [Third-party notices](THIRD_PARTY_NOTICES.md)
