# Inspire Bridge

A small iPhone app for **Inspire** indoor bikes (the ones that advertise as `ICxxxxxx`):

- connects to the bike over Bluetooth and shows cadence, resistance, estimated power and speed
- re-broadcasts the data as a standard **FTMS** smart bike + **Cycling Power** sensor named `Inspire QZ`, so **Zwift**, **MyWhoosh** and other apps on another device (e.g. an iPad) can use it
- saves the ride to **Apple Health** as an indoor cycling workout
- shows live metrics on the **lock screen** and in the **Dynamic Island**

## Limitations

- **Read-only.** The protocol for setting the Inspire's resistance is unknown, so ERG mode and slope simulation can't change it. Turn the knob yourself (switch ERG off in Zwift workouts).
- **Power and speed are estimates** calculated from cadence and resistance, using the formula from qdomyos-zwift. The bike doesn't measure them. The default formula jumps at 90 rpm.
- **Pair while the app is open.** iOS hides the app's Bluetooth advertisement when it's in the background, so pair `Inspire QZ` in Zwift with the app on screen. After that you can lock the phone.
- No heart rate yet.

## Build

Requirements: Xcode 16+ (iOS 17 SDK), [XcodeGen](https://github.com/yonaskolb/XcodeGen), and a paid Apple Developer account (HealthKit and Live Activities need it on a device).

```sh
brew install xcodegen
cp Config/Local.xcconfig.example Config/Local.xcconfig   # set DEVELOPMENT_TEAM and BUNDLE_ID_PREFIX
xcodegen generate
open InspireBridge.xcodeproj
```

Tests (simulator, protocol and packet encoding only):

```sh
xcodebuild -project InspireBridge.xcodeproj -scheme InspireBridge \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' test
```

## Credits

The Inspire protocol, the power formula and the FTMS packet layout are ported from [qdomyos-zwift](https://github.com/cagnulein/qdomyos-zwift) by Roberto Viola and contributors (GPL-3.0).

## License

GPL-3.0. See [LICENSE](LICENSE).
