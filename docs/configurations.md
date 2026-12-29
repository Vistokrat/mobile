# Vistokrat · Saved table settings

**English** · [Русский](configurations.ru.md)

## Save or reuse a setup

On Android, open **New game**, **Live game** or the host's **Play nearby** setup. Tap the bookmark icon **Мои настройки**. Each mode has a separate list on this device. Choose **Сохранить текущие** to save the settings currently shown. Each list holds up to 32 entries with names of up to 40 characters. Reusing an existing name requires confirmation.

Tap a saved entry to review the differences and choose **Применить**. This returns you to the setup screen. You still choose when to deal, open the live scoresheet or offer the conditions to Bluetooth guests. Applying a preset leaves player names intact. Changing rules during a running game does not open the library.

The menu next to a saved name offers copy, export and deletion. Deletion requires confirmation and leaves existing games intact.

## Share a configuration

Choose **Экспорт в JSON** and select a destination in the Android document picker. To import the file on another device, open the same game mode, choose **Импорт из JSON** and select the document. Check the preview and choose **Сохранить в списке**. The app asks for a local name. Tap the newly saved entry to apply it.

The exported file contains table options only. It excludes the private library label, player names, profile identifiers, online credentials, scores, history and paths. The library uses app-private device storage excluded from Android backup. Keep an exported copy before uninstalling or clearing app data.

## File contract

[GameConfig](../lib/config/game_config.dart) accepts a single UTF-8 JSON object up to 8 KiB. Version 1 requires the exact set of fields below. Duplicate keys, unknown fields, nested objects, nested arrays, malformed input, wrong types and out-of-range values are rejected before saving.

| Fields | Allowed values |
| --- | --- |
| `format`, `version`, `mode` | `vistokrat.setup`, integer `1`, current mode `local`, `live` or `nearby` |
| `humans`, `bots`, `dealer` | 1–6 people. Local solo has two bots. A local pair may have a third seat for a bot. Other modes require 2–6 people without bots. Each bot level is an integer 0–3. Dealer seats start at 1. |
| `profile`, `target` | `sochi`, `peter`, `rostov`, `gdansk` or `nk`. Target 1–100. Gdańsk and New Kakhovka retain the built-in target. |
| `timer`, `peek`, `no_dummy`, `hard` | Booleans. A timer requires a digital table. Peeking is restricted to solo and nearby play. No dummy requires two seats. Hard whist requires Peter. |
| `progress`, `starts` | Each list has 1–12 integers. Prices are 1–100 and exit bids 6–10. |
| `escape`, `zero`, `enabled` | Exit penalty 0, 2 or 3. Zero-trick rule `mountain`, `pool` or `none`. Enabled options are distinct rule names editable in this mode and convention. |

The [Android channel](../android/app/src/main/kotlin/com/preferans/preferans/ConfigFiles.kt) handles one system-picker result at a time. It accepts document grants for a single content URI. Library writes compare the previous snapshot and use an atomic file. Cancelling either picker leaves the library untouched.

Run `flutter test --no-pub test/game_config_test.dart` in the mobile repository. The tests mock the Android channel. On a device, also check cancellation, a real export and reimport, and an oversized document.
