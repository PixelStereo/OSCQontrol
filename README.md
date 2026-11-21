# Kadran Mobile

A native iOS and Android OSC controller for the Pixel Stereo ecosystem. Kadran Mobile discovers OSCQuery devices on the local network, browses their parameters, and builds a pocket-sized control surface.

## First slice

- Bonjour discovery for OSCQuery services, with manual host and port entry
- OSCQuery namespace browsing
- Saved faders and switches, persisted on the phone
- OSC messages sent directly to the selected device over UDP
- A dark, high-contrast control surface designed for quick use on a phone

## Stack

- Expo SDK 58, React Native 0.88, TypeScript
- Expo Modules API for the native UDP transport
- react-native-zeroconf for Bonjour/mDNS discovery
- OSCQuery for discovery and parameter browsing; OSC over UDP for control

The networking modules require a development or production build. Expo Go cannot load them.

## Development

Run npm install, then npx expo prebuild, npx expo run:ios, or npx expo run:android.

On iOS, allow local-network access when prompted. The phone and OSCQuery device need to be on the same local network. If a device does not advertise OSCQuery, add its host and OSCQuery port manually.
