# Luminar

[![CI](https://github.com/snwagbata/luminar/actions/workflows/ci.yml/badge.svg)](https://github.com/snwagbata/luminar/actions/workflows/ci.yml)

Luminar is a Flutter app that sets up and controls Sengled Dual Mode Bluetooth Mesh bulbs without Sengled's apps or nRF Mesh. It creates its own mesh network, adds bulbs to it, and controls on/off, brightness, color temperature, color, and scenes.

Luminar is tested on Android. It also builds for iOS, with the Bluetooth permission text, app icon, and splash screen, but the iOS app hasn't been run on an iPhone yet. Home-screen widgets and app shortcuts are Android-only.

<p align="center">
  <img src="docs/screenshots/home-light.png" width="240" alt="The home screen: an All lights tile showing 2 of 3 lights on, a row of scenes, and a tile for each light.">&nbsp;&nbsp;&nbsp;&nbsp;<img src="docs/screenshots/lights-dark.png" width="240" alt="The desk lamp's controls in dark mode: brightness, warmth, white tones, and the power-on default.">&nbsp;&nbsp;&nbsp;&nbsp;<img src="docs/screenshots/add-light-light.png" width="240" alt="The Add a light sheet, listing two reset bulbs ready to add with their signal strength.">
</p>

## Features

- **Setup without other apps:** Luminar adds a reset bulb to its own network in about 10 seconds.
- **All lights at once:** the All lights tile and scenes reach every bulb in one group message, so they change together. Dimming all lights leaves the ones that are off alone.
- **Each light on its own:** tap its tile to switch it, drag across it to dim it. The tune button opens warmth, color (on color bulbs), rename, remove, and a power-on default.
- **Scenes:** use a built-in one, make your own from a brightness and a white, or save the current look of every light.
- **Reset detection:** a bulb reset with its light switch shows **Was reset**, and **Set up again** keeps its name and place in the list.
- **Android widgets and app shortcuts:** switch all lights or just one, or pick a scene, from the home screen without opening the app.
- **Fast reconnect:** Luminar connects to your lights in about 4 seconds when it opens, and by itself after a dropped connection or when Bluetooth comes back on.
- **Backups:** a backup code restores your lights on another phone.

## Install on an Android phone

1. Build the APK:

   ```bash
   flutter build apk --release
   ```

2. Copy `build/app/outputs/flutter-apk/app-release.apk` to the phone and open it. Allow installs from that source when Android asks.

   The APK is signed with the debug key, which is fine for installing it on your own phone.

3. Open Luminar and allow **Nearby devices** when asked.

## Add a bulb

1. Reset the bulb: with it on, turn it off and on five times quickly until it flashes.
2. Tap **Add a light** and pick the bulb (`BLE Bulb_XXXX`). The bulb blinks while Luminar sets it up.

A bulb that's still in another network, such as one set up with nRF Mesh, doesn't appear under **Add a light**. If Luminar connects to one, it tells you to reset it.

### Bulbs reset outside the app

Luminar recognizes your bulbs by their Bluetooth address. When one of them advertises as a new bulb, Luminar marks its light **Was reset**. Tap **Set up again** to add it back with the same name and place in the list. **Add a light** also labels a reset bulb with the light it used to be.

## Debugging with real bulbs

**Activity log** (in Settings) shows every provisioning and network PDU in both directions, plus decoded access messages. Use **Share** to send it somewhere. The bulb's Composition Data is logged when it's configured.

## Widgets and app shortcuts (Android)

Luminar offers three home-screen widgets:

- **Lights on/off** (1×1) toggles every light.
- **Lights and scenes** (4×1) adds Relax, Read, Daylight, and Night.
- **One light** (1×1) toggles a light you choose when you add the widget.

Long-press the app icon for the same actions as app shortcuts. You can drag a shortcut onto the home screen as its own icon. Some launchers show only four shortcuts, so Night appears only when you add it to the home screen.

Widgets and shortcuts run their action without opening the app.

A tap runs `lib/widget_entry.dart` in a background isolate (`home_widget`):
- If Luminar is running, the tap is handed to it over the isolate name server and uses its open connection. That takes about 0.1 s.
- Otherwise the isolate connects, sends one group message and disconnects. That takes about 5–6 s, most of it Android starting the process and opening the Bluetooth link.

The widget shows **…** while it works and **Retry** if no light was in range. Tapping **Retry** opens Luminar, which reconnects and says what went wrong. The native side is `LuminarWidgets.kt`, `OneLightConfigureActivity.kt`, and `ShortcutActivity.kt` in `android/app/src/main/kotlin/app/luminar/luminar/`. Shortcuts are declared in `android/app/src/main/res/xml/shortcuts.xml`.

Force-stopping Luminar in Android settings turns its widgets off until you open the app again. That's an Android rule for force-stopped apps.

## Backups

**Back up lights** produces a `LAMPLIGHT1:` code. Luminar also reads backup codes from the Lamplight web app. Restoring adds 100,000 to the sequence number so bulbs don't reject messages as replays.

## Architecture

Layered as the Flutter architecture guide recommends: views and view models (MVVM) on top of repositories and services, with use cases for flows that span repositories.

| Path | What it does |
|---|---|
| `lib/data/mesh/` | Pure Dart Bluetooth Mesh protocol: key derivation (s1, k1–k4), network PDUs with obfuscation, segmentation and reassembly, proxy SAR, provisioning math, and access messages for every SIG model the bulbs expose. |
| `lib/data/services/` | Wrappers around the outside world. `BleService` (with the `flutter_reactive_ble` implementation) scans and opens GATT links. `MeshProxyService` is the proxy connection: network and transport layers, request/reply matching, segment acks, group sends. `ProvisioningService` runs PB-GATT. `HomeStore` persists the home in the keystore. `HomeWidgetService` draws the widgets. `ActivityLog` records every PDU. |
| `lib/data/repositories/` | The single sources of truth. `HomeRepository` (keys, lights, scene names, SEQ), `ConnectionRepository` (finding our proxy, connecting, noticing reset bulbs), `LightRepository` (configuration, the All lights group, control, CTL setup, scheduler, what the lights report), `SceneRepository`, `ProvisioningRepository` (scanning for and provisioning new bulbs), `WidgetRepository` (widget state, and taps passed between isolates). |
| `lib/domain/models/` | Immutable models (`freezed`): `Home`, `Light`, `LightState`, plus `Preset`, `NearbyBulb`, and `WidgetAction`. |
| `lib/domain/use_cases/` | `AddLightUseCase` (provision, reconnect as proxy, configure), `ConnectUseCase` (connect, then finish setups and sync states), and `WidgetActionUseCase` (a widget tap while the app isn't running). |
| `lib/widget_entry.dart` | The background entry point for widget and shortcut taps. |
| `lib/ui/features/` | One folder per feature (`home`, `add_light`, `activity_log`), each with `view_models/` and `views/`. View models own the user-facing messages; repositories return typed results. |
| `lib/ui/core/` | Theme and shared widgets. |
| `lib/config/dependencies.dart` | The object graph, provided to the widget tree with `provider`. Tests build the same graph over simulated bulbs. |
| `test/` | Mirrors `lib/`. Mesh protocol tests check against independent sources, named in each test file's header. Repository and view model tests run against simulated bulbs that relay over a simulated mesh (`test/support/mock_bulb.dart`, `test/support/harness.dart`). |

After changing a `freezed` model, regenerate with `dart run build_runner build --delete-conflicting-outputs`.

### Supported models

At setup, Luminar reads each bulb's Composition Data and binds its AppKey to every model it supports:

- Generic OnOff
- Light Lightness
- Light CTL
- Light CTL Setup: temperature range and default state
- Light HSL: color, on bulbs that have it
- Scene and Scene Setup: store, recall, register, delete
- Scheduler and Scheduler Setup: register and actions

The vendor model (`0x05040000`) is undocumented. `LightRepository.sendRaw` can send it raw bytes.

The bulbs don't expose a Time Server, and the Scheduler needs one to know the current time, so schedules may never fire. The Scheduler messages are implemented and tested against the simulated bulb. Test them on real hardware before building a schedules screen.

## Development

Run the tests:

```bash
flutter test
```

To regenerate the README screenshots in `docs/screenshots/`, run the app against simulated bulbs:

```bash
flutter test tool/screenshots/take_screenshots.dart
```

### Icon and splash

`tool/brand/render_brand_assets.dart` renders them into `assets/brand/`. To regenerate them for each platform, run these commands in order:

```bash
flutter test tool/brand/render_brand_assets.dart
```

```bash
dart run flutter_launcher_icons
```

```bash
dart run flutter_native_splash:create
```

### iOS

To check that the iOS app builds, without code signing, run:

```bash
flutter build ios --no-codesign
```

To run it on an iPhone, open `ios/Runner.xcworkspace` in Xcode and choose your team under **Signing & Capabilities**. The iOS Simulator has no Bluetooth, so it can't reach bulbs.

### Android SDK

`compileSdk` is 37 because `permission_handler` and `flutter_reactive_ble` require it. `targetSdk` follows Flutter's default.

## License

Luminar is released under the [MIT License](LICENSE).

The bundled Figtree and Bricolage Grotesque fonts are licensed under the SIL Open Font License; their license files are in `google_fonts/`. The bulb and power icons are from Material Icons, licensed under the Apache License 2.0.

Luminar is an independent project. It isn't affiliated with or endorsed by Sengled. Sengled is a trademark of its owner, and the name is used here only to say which bulbs Luminar works with.
