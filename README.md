# Kadran Mobile

A native iOS and Android OSC controller for the Pixel Stereo ecosystem. Built with Expo and React Native, with local OSCQuery discovery, tactile controls, and saved control surfaces.

## Status

Early development. The repository is being set up around a first mobile controller slice: network discovery, device browsing, OSC output, and a responsive control surface.

## Stack

- Expo + React Native + TypeScript
- Native development builds for Bonjour/mDNS and UDP
- OSCQuery for device discovery and parameter browsing
- OSC over UDP for control

## Development

```sh
npm install
npx expo run:ios
npx expo run:android
```

Expo Go is not sufficient: this app uses native local-network modules and needs a development build.
