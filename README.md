# Kadran Mobile

A Flutter app for controlling OSC devices from iOS and Android.

The first step is a small, responsive app shell with a custom dark Kadran surface. OSCQuery discovery, UDP control, and saved controls will be added incrementally.

## Stack

- Flutter and Dart
- Native Swift and Kotlin integrations for Bonjour/NSD discovery and OSC over UDP
- Cloud builds for signed iOS and Android test versions

## Run locally

Install the Flutter SDK, clone the repository, and check out the working branch:

```sh
git clone git@github.com:PixelStereo/Kadran-app.git
cd Kadran-app
git switch --track origin/codex/mobile-foundation
flutter create --platforms=ios,android --project-name kadran_mobile .
flutter run
```

The iOS platform project can also be built by a cloud macOS build service; local Xcode is not required for cloud builds. The native networking layer and device signing setup are the next steps.
