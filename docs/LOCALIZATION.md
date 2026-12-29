# Adding a language to Vistokrat

[Русский](LOCALIZATION.ru.md)

Run commands from `mobile/`. The client uses Dart maps in `lib/l10n/`. Russian is the reference language and the fallback for older profiles.

## Add a catalog

1. Copy `ru.dart` to a new file such as `de.dart`. Rename the map to `de`. Translate the values and preserve all keys, including the ones with numeric suffixes.
2. In `catalog.dart`, import `de.dart`, add `'de': de` to `catalogs` and `'de': 'Deutsch'` to `languageNames`. Use a language code such as `de`. Regional variants would require updating the `Locale(code)` construction in `lib/main.dart`.
3. Open the profile and select Deutsch. The picker in `player_hub.dart` reads `languageNames`. Confirm that `GlobalMaterialLocalizations.delegates` supports the locale in the running app. Check the back button, dialogs, text selection and accessibility labels.

For example, the score sheet uses `msgText('scoreWhists', [names[j], whists[i][j]])`. The English entry is `'scoreWhists': 'Whists against {p1} · {p2}'`. A translation may move a placeholder but must preserve each occurrence. Pass names and numbers as arguments. A missing translation falls back to Russian at runtime and fails catalog validation.

## Preserve game data

- Keep `PlayerBook.book['language']` at the top level, shared by local profiles. The profile updates `appLanguage` after saving. `application.dart` restores the selection on load. An unknown code falls back to `ru`.
- Use `gameTerm` for known engine messages and `cardMark` for displayed card codes. Unknown dynamic messages retain their original wording. Add a precise match and a refusal test for each new pattern.
- Preserve player names, IDs, room codes, free-form notes, saved records, engine action IDs and card encodings. Keep Rust scoring and the transport payload independent of display text.

## Check the change

```sh
flutter analyze --no-pub lib test
flutter test --no-pub test/localization_test.dart test/client_test.dart
```

These commands assume an initialized Flutter workspace. The catalog test covers every registered language. Extend the widget tests for the new language. Check saving, a failed save, reopening the app, switching back and the same bid and score with labels on and off. Check 320 dp and enlarged text. Update local verification snapshots only after review. Leave the hooks unchanged.
