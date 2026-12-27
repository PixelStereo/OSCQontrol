<p align="center"><img src="assets/icon_1024.png" alt="OSCQontrol" width="128"></p>

<h1 align="center">OSCQontrol</h1>

<p align="center"><strong>Your whole rig, under your fingers.</strong><br>
Find the OSCQuery devices on your network and play them on touch pages you build in seconds.<br>
iPhone · iPad · Mac · Windows · Linux · Raspberry Pi</p>

## Download

<!-- release-downloads:start -->
**LATEST VERSION · [v1.0.0](https://github.com/PixelStereo/OSCQontrol/releases/tag/v1.0.0)**

[![macOS Apple Silicon](https://img.shields.io/badge/macOS-Apple_Silicon-6b7787?style=for-the-badge&logo=apple&logoColor=white&labelColor=1a1c20)](https://github.com/PixelStereo/OSCQontrol/releases/download/v1.0.0/OSCQontrol-macos-universal-v1.0.0.zip)&nbsp;&nbsp;[![macOS Intel](https://img.shields.io/badge/macOS-Intel-515b69?style=for-the-badge&logo=apple&logoColor=white&labelColor=1a1c20)](https://github.com/PixelStereo/OSCQontrol/releases/download/v1.0.0/OSCQontrol-macos-universal-v1.0.0.zip)&nbsp;&nbsp;[![Windows Installer](https://img.shields.io/badge/Windows-Installer-2b6fb6?style=for-the-badge&logo=windows&logoColor=white&labelColor=1a1c20)](https://github.com/PixelStereo/OSCQontrol/releases/download/v1.0.0/OSCQontrol-windows-x64-v1.0.0-Setup.exe)&nbsp;&nbsp;[![Linux AppImage](https://img.shields.io/badge/Linux-AppImage-b8821c?style=for-the-badge&logo=linux&logoColor=white&labelColor=1a1c20)](https://github.com/PixelStereo/OSCQontrol/releases/download/v1.0.0/OSCQontrol-linux-x64-v1.0.0.AppImage)&nbsp;&nbsp;[![Raspberry Pi AppImage](https://img.shields.io/badge/Raspberry_Pi-AppImage-a22846?style=for-the-badge&logo=raspberrypi&logoColor=white&labelColor=1a1c20)](https://github.com/PixelStereo/OSCQontrol/releases/download/v1.0.0/OSCQontrol-linux-arm64-v1.0.0.AppImage)
<!-- release-downloads:end -->

## Tap a parameter. Get a control.

- **🔎 Devices appear by themselves** through Bonjour. Add others by `address:port`, including **plain OSC** receivers whose addresses you declare.
- **🎛 Controls for every kind of value**: faders, encoders, numbers, switches, buttons, menus, colour, XY pads, ADSR, multi-sliders, multi-ball pads, peak meters, graphs and LEDs. Several fingers at once, haptics, double tap to return to the default.
- **✋ Build pages by touch**: long press to move, drag a corner to resize, multi-select, duplicate, copy and paste, undo and redo, sections, pages and named views.
- **🪄 One control, many parameters**, each with its own range, curve and axis.
- **🌊 Make it move well**: 18 filters (smoothing, shape, timing, triggers, drawn curve) and physics (Interpolate, Mass-Spring) per tile.
- **📡 It is a device too**: OSCQontrol publishes its own pages and controls over OSCQuery.
- **💾 Take your interfaces with you** as `.oscqontrol` files (Files, AirDrop, share sheet), in both directions between phone and desktop.

## Share your page with any browser

On a computer, OSCQontrol can serve its interface on your network (**Preferences › Web page on the network**, with an optional code), at `http://<computer address>:47800/`:

- `/` is the full interface: devices, their trees, and the page you are building. From another machine it answers only if you set a code.
- `/control` is the controls alone: a phone, tablet or second computer plays and edits the page.

## Free, and unlocked once

The free version holds **5 widgets** on a page. A single purchase removes the limit, with no subscription: through the store on iOS and Android, with a signed serial number on Mac, Windows and Linux.

## Install on a computer

- **macOS** (Apple Silicon and Intel): unzip and drag `OSCQontrol.app` into Applications. It is signed ad hoc, not notarized: on first launch allow it in *System Settings › Privacy & Security › Open Anyway*. If macOS says it is damaged, and only for a file downloaded here: `xattr -dr com.apple.quarantine /Applications/OSCQontrol.app`.
- **Windows**: run the installer. It is not signed: *More info › Run anyway*.
- **Linux and Raspberry Pi 4/5 (64-bit)**: `chmod +x OSCQontrol-linux-*.AppImage` and run it, or unpack the `.tar.gz` and start `oscqontrol`. GTK 3 is required.

iOS builds go to TestFlight and Android builds to Google Play's internal testing track; neither is a public store listing yet.

## For developers

OSCQontrol is a Flutter application.

| Folder | Role |
|---|---|
| `lib/core` | Pure Dart: control model and `.oscqontrol` JSON, OSC codec, OSCQuery tree, filters, physics, grid |
| `lib/net` | OSCQuery client (HTTP, WebSocket, UDP) and server, Bonjour discovery, web page server |
| `lib/state` | Devices, page, playing engine, the OSCQontrol device, autosave |
| `lib/ui` | Theme, tiles and widgets (`controls/`), grid, explorer, inspector, sheets |
| `test` | Core, network (against a fake device) and gesture tests |
| `tool` | `fake_device.dart` (an OSCQuery device to try with), icon and web page generators |

```sh
tool/fetch_pxs.sh   # once, and after changing the pxs-flutter version (./build.sh does it)
flutter pub get
PXS_C_LIBRARY=/path/to/libpxs_c.dylib flutter test   # cmake -S pxs-core -B /tmp/pxs -DPXS_CORE_BUILD_SHARED_C=ON && cmake --build /tmp/pxs --target pxs_c
dart run tool/fake_device.dart    # then add 127.0.0.1:5678 in OSCQontrol
flutter run
```

The web interface: `lib/net/web_server.dart` puts pxs-core's server of a controls page (`PxsControlHub`) on a port and does what the pages ask, `assets/web/shell.html` is the full interface (edited by hand, but for the style it shares with pxs-qt), `assets/web/controls.html` the controls page. `python3 tool/extract_web_page.py` generates the page and the shared style from pxs-qt (do not edit them).

### Builds and releases

- `Flutter builds` analyses, tests and builds the Android debug APK.
- `iOS TestFlight` analyses, tests, signs and uploads the IPA on each push to `main`. Secrets: `APP_STORE_CONNECT_ISSUER_ID`, `APP_STORE_CONNECT_KEY_IDENTIFIER`, `APP_STORE_CONNECT_PRIVATE_KEY` (content of the `.p8`) and `CERTIFICATE_PRIVATE_KEY` (PEM RSA key of the Apple Distribution certificate). App id: `com.pixelstereo.oscqontrol`.
- `Android release` builds the signed App Bundle; a `vX.Y.Z` tag also sends it to Google Play's internal track. Secrets: `PXS_READ_TOKEN`, `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD` and `PLAY_SERVICE_ACCOUNT_JSON` (a service account allowed in the Play Console). The first bundle is uploaded by hand: the API refuses an app with no version. App id: `com.pixelstereo.oscqontrol`.
- To publish a version, set it in `pubspec.yaml` (`version:`) and in `kVersion` (`lib/ui/sheets.dart`), merge, then push the matching `vX.Y.Z` tag. `Desktop builds` builds, starts and publishes the files and updates the download links above. A tag that does not match `pubspec.yaml` fails.

### Serial numbers

The private key stays with you, outside any repository, with a backup: lose it and no more numbers can be issued for apps already shipped; leak it and anyone can make them.

```sh
dart run tool/licence.dart keygen ~/oscqontrol.licencekey            # once: writes the public key into lib/state/licence_key.dart, to commit
dart run tool/licence.dart issue ~/oscqontrol.licencekey "Customer name"
```

A serial carries the customer's name and the date; it is not tied to a machine. Since the code is public, this does not stop someone from removing the check and rebuilding.

## License

© 2026 Pixel Stereo, all rights reserved. The code is published to be read: it is not open source, and only Pixel Stereo may distribute or sell OSCQontrol. See [LICENSE](LICENSE). Versions previously published under AGPL-3.0 remain under AGPL-3.0.

