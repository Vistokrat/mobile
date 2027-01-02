![Vistokrat for Android](docs/cover.svg)

# Vistokrat for Android

**English** · [Русский](README.ru.md) &nbsp; / &nbsp; `0.1.16+35` · [Workspace](https://github.com/Vistokrat/workspace) · [Checks](.github/workflows/mobile.yml)

Learn Preferans, play against bots, keep score at a real table or host a game over Bluetooth. All four modes work offline. Choose your language on first launch or in your profile.

**[Test APKs for Android 7.0+](https://github.com/Vistokrat/mobile/releases/tag/v0.1.16%2B35)** · Choose `arm64-v8a` or `x86_64`. [Upgrade from +32 manually](HOWTOINSTALL.md). Starting with +33, the app checks GitHub Releases for `status.json` at startup. You can also use **Profile & stats → Check for updates**. You decide whether to download the APK and confirm installation in Android.

The public APK has no game server configured. [Play online](docs/online-play.md), friends, messages and filling a table with bots require a separate build with your local test server’s public CA certificate and server `0.3.0`.

[Install and run](HOWTOINSTALL.md) · [Interfaces and compatibility](ICD.md) · [Changelog](CHANGELOG.md)

[Online profile, invitations and ratings](docs/online-play.md) · [Saved table settings](docs/configurations.md)

<p align="center">
  <img src="docs/menu.png" width="30%" alt="Game modes">
  &nbsp;<img src="docs/bid.png" width="30%" alt="Bidding against bots">
  &nbsp;<img src="docs/trick.png" width="30%" alt="Guided trick">
</p>

## Get started

Run these commands from the repository root to test the interface without a server or native library.

```sh
flutter pub get --enforce-lockfile
flutter test --no-pub test/startup_test.dart test/platform_audio_test.dart test/platform_nearby_test.dart test/platform_online_test.dart test/app_updates_test.dart
```

| Task | Implementation and tests |
| --- | --- |
| Startup and menus | [main.dart](lib/main.dart), [application.dart](lib/application.dart), [menu.dart](lib/menu.dart), [startup test](test/startup_test.dart) |
| Play a hand | [Table](lib/live_table.dart), [deck](lib/deck.dart), [gestures and state](test/live_table_test.dart) |
| Score an in-person game | [Entry](lib/secretary.dart), [score sheet](lib/scores.dart), [validation tests](test/secretary_test.dart) |
| Platform integration | [Adapters](lib/platform), [Android](android/app/src/main), [engine client](lib/engine.dart) |
| Networking | [Session and snapshot validation](lib/online_api.dart), [screens](lib/online.dart), [test](test/online_ui_test.dart) |
| Android test updates | [Prompts](lib/app_updates.dart), [installer](android/app/src/main/kotlin/com/preferans/preferans/AppUpdates.kt), [tests](test/app_updates_test.dart) |

## Where changes belong

The separate Rust repository `engine` owns the rules and saved games. The `server` repository manages rooms. Add each feature to the module that owns it and keep tests nearby. Isolate new Android dependencies in adapters. If the protocol changes, update the ICD and test both sides, including rejection of an incompatible older version.

[pubspec.yaml](pubspec.yaml) sets the client version. [engine.rev](engine.rev) pins the engine version used for builds. The client tag is `v0.1.16+35`. Layout changes do not require a new server version.

## Assets and references

Cards use vector graphics. The app includes the font licenses for [Manrope](assets/fonts/Manrope-OFL.txt) and [Lora](assets/fonts/Lora-OFL.txt).

The [card and button sounds](android/app/src/main/res/raw) use 11 edited effects from Kenney Vleugels’ [Casino Audio 1.1](https://kenney.nl/assets/casino-audio), released under [CC0](https://creativecommons.org/publicdomain/zero/1.0/).

Descriptions of screenshots from [SmartPref Pro](https://mwm.ai/apps/smartpref-pro/1486093981) and [Preferans: Classic Card Game](https://mwm.ai/apps/preferans-classic-card-game/1567727226) informed the compact bidding grid and summary. The score sheets follow three photos supplied by the project owner. The short reminders for each phase draw on a [Pinterest guide](https://guide.pinterest.com/design/card-game-instructions-printable/). The APK contains no external images or graphics from other games.

## Updating documentation

Update both languages in the same commit. Keep commands identical and link to documents in the reader’s language. CI checks that the required pairs are present.

## License

Source code is licensed under the [GNU Affero General Public License v3.0](LICENSE) (`AGPL-3.0-only`). Third-party assets retain their own licenses: [Manrope](assets/fonts/Manrope-OFL.txt) and [Lora](assets/fonts/Lora-OFL.txt) fonts under `SIL OFL-1.1`, and Kenney Vleugels’ Casino Audio 1.1 sound effects under `CC0-1.0`.
