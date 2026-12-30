![Vistokrat for Android](docs/cover.svg)

# Vistokrat for Android

**English** · [Русский](README.ru.md) &nbsp; / &nbsp; `v0.1.15+32` · [Workspace](https://github.com/Vistokrat/workspace) · [Checks](.github/workflows/mobile.yml)

Learn Preferans, play against bots, keep score at a real table or host a game over Bluetooth. This Flutter client also supports **Play online** («Играть онлайн») in a dedicated build that includes the local server’s public certificate.

[Install and run](HOWTOINSTALL.md) · [Interfaces and compatibility](ICD.md) · [Changelog](CHANGELOG.md)

[Online profile, invitations and ratings](docs/online-play.md) · [Saved table settings](docs/configurations.md)

**Android 7.0 (API 24) or later** · [Test APKs](https://github.com/Vistokrat/mobile/releases/tag/v0.1.15%2B32) for ARM64 and x86_64 include local play and Bluetooth. For Play online, build a separate client using your own test server’s certificate.

<p align="center">
  <img src="docs/menu.png" width="30%" alt="Game modes">
  &nbsp;<img src="docs/bid.png" width="30%" alt="Bidding against bots">
  &nbsp;<img src="docs/trick.png" width="30%" alt="Guided trick">
</p>

## Get started

Run these commands from the repository root to test the interface without a server or native library.

```sh
flutter pub get --enforce-lockfile
flutter test --no-pub test/startup_test.dart test/platform_audio_test.dart test/platform_nearby_test.dart test/platform_online_test.dart
```

| Task | Implementation and tests |
| --- | --- |
| Startup and menus | [main.dart](lib/main.dart), [application.dart](lib/application.dart), [menu.dart](lib/menu.dart), [startup test](test/startup_test.dart) |
| Play a hand | [Table](lib/live_table.dart), [deck](lib/deck.dart), [gestures and state](test/live_table_test.dart) |
| Score an in-person game | [Entry](lib/secretary.dart), [score sheet](lib/scores.dart), [validation tests](test/secretary_test.dart) |
| Platform integration | [Adapters](lib/platform), [Android](android/app/src/main), [engine client](lib/engine.dart) |
| Networking | [Session and snapshot validation](lib/online_api.dart), [screens](lib/online.dart), [test](test/online_ui_test.dart) |

## Where changes belong

The separate Rust repository `engine` owns the rules and saved games. The `server` repository manages rooms. Add each feature to the module that owns it and keep tests nearby. Isolate new Android dependencies in adapters. If the protocol changes, update the ICD and test both sides, including rejection of an incompatible older version.

[pubspec.yaml](pubspec.yaml) sets the client version. [engine.rev](engine.rev) pins the engine version used for builds. A client tag looks like `v0.1.15+32`. Layout changes do not require a new server version.

## Assets and references

Cards use vector graphics. The app includes the font licenses for [Manrope](assets/fonts/Manrope-OFL.txt) and [Lora](assets/fonts/Lora-OFL.txt).

The [card and button sounds](android/app/src/main/res/raw) use 11 edited effects from Kenney Vleugels’ [Casino Audio 1.1](https://kenney.nl/assets/casino-audio), released under [CC0](https://creativecommons.org/publicdomain/zero/1.0/).

Descriptions of screenshots from [SmartPref Pro](https://mwm.ai/apps/smartpref-pro/1486093981) and [Preferans: Classic Card Game](https://mwm.ai/apps/preferans-classic-card-game/1567727226) informed the compact bidding grid and summary. The score sheets follow three photos supplied by the project owner. The short reminders for each phase draw on a [Pinterest guide](https://guide.pinterest.com/design/card-game-instructions-printable/). The APK contains no external images or graphics from other games.

## Updating documentation

Update both languages in the same commit. Keep commands identical and link to documents in the reader’s language. CI checks that the required pairs are present.
