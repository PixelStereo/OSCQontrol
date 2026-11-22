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

## Install a development build on an iPhone

The `development` EAS profile creates an installable iPhone development build with internal distribution. EAS can manage the Apple signing certificate and ad hoc provisioning profile remotely; signing keys must stay in EAS and should never be committed to this repository.

You need an Apple Developer Program membership with permission to create signing credentials, an Expo account, and the iPhone you want to test.

From a Mac or PC with Node.js and Git:

```sh
git clone git@github.com:PixelStereo/Kadran-app.git
cd Kadran-app
git switch --track origin/codex/mobile-foundation
npm install
npx eas-cli login
npx eas-cli init
npx eas-cli device:create
```

Open the device-registration link on your iPhone and follow its prompts. Then create the signed build:

```sh
npx eas-cli build --platform ios --profile development
```

On the first build, sign in to the Apple Developer account when EAS asks and choose to let EAS manage the signing credentials. When the build finishes, open its install link on the iPhone and install Kadran. iOS 16 and later may ask you to enable Developer Mode under **Settings → Privacy & Security → Developer Mode**.

Because this profile installs a development client, start the JavaScript bundler on your computer with `npm start` whenever you want to open the app. Keep the iPhone and computer on the same local network, then open Kadran and connect to the development server.

If you do not have Apple Developer Program access, EAS cannot create the ad hoc iPhone signature. The alternative is a local Xcode build signed with your Apple ID on a Mac.

## Development

Run npm install, then npx expo prebuild, npx expo run:ios, or npx expo run:android.

On iOS, allow local-network access when prompted. The phone and OSCQuery device need to be on the same local network. If a device does not advertise OSCQuery, add its host and OSCQuery port manually.

This is an early build. It has not been compiled or exercised with physical hardware. Compound OSC types, macros, and interface file sharing are still to come.
