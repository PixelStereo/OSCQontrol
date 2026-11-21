# Kadran Mobile

A native iOS and Android OSC controller for the Pixel Stereo ecosystem. Kadran Mobile discovers OSCQuery devices on the local network, browses their parameters, and builds a pocket-sized control surface.

## First slice

- Bonjour discovery for OSCQuery services, with manual host and HTTP-port entry
- OSCQuery host information and namespace browsing
- Multiple saved control pages, reusable controls across pages, and page rename/delete
- Float/integer faders, boolean switches, and string-choice selectors
- OSC messages sent directly to each device over UDP
- Readable value sync using OSCQuery WebSocket LISTEN, with HTTP polling fallback
- Devices and surfaces persisted locally on the phone

## Stack

- Expo SDK 58, React Native 0.88, TypeScript
- Expo Modules API for the native UDP transport
- react-native-zeroconf for Bonjour/mDNS discovery
- OSCQuery for discovery and parameter browsing; OSC over UDP for control

The networking modules require a development or production build. Expo Go cannot load them.

## Development

Run npm install, then npx expo prebuild, npx expo run:ios, or npx expo run:android.

On iOS, allow local-network access when prompted. The phone and OSCQuery device need to be on the same local network. If a device does not advertise OSCQuery, add its host and OSCQuery port manually.

This is an early build. It has not been compiled or exercised with physical hardware. Compound OSC types, macros, and interface file sharing are still to come.
