# Vistokrat client contracts

**English** · [Русский](ICD.ru.md)

Mobile `0.1.16+33` uses engine `v0.1.1+2`. Only the lab build connects to game server `0.3.0`. The Android application ID is `com.preferans.preferans` and the Dart package is `preferans`. The client version, API version and game revision advance independently.

## UI and engine

[Engine.call](lib/engine.dart) accepts a JSON object. The [native adapter](lib/platform/native_engine.dart) obtains the app’s private directory and calls [dispatch](lib/bridge/api.dart) through flutter_rust_bridge 2.13.0. Use the preferans_engine package specified in [engine.rev](engine.rev). An ABI change requires updating both the Rust and Dart sides of the bridge together.

A successful `{"op":"catalog"}` request returns an object with `ok: true`, `games` and profile information. Writes require the current revision and an action ID. On rejection the app receives EngineFailure. The rejected request must leave the previous deal’s result intact. The [SQLite test](test/native_test.dart) uses a separate directory. The engine’s ICD (engine/ICD.md) describes the database schema and scoring units. The client displays the result calculated by the engine.

## Online identity and invitations

[OnlinePlayer](lib/online_player.dart) saves a randomly generated installation credential before contacting `profile`. The online build stores it on the `preferans/online-profile` channel separately from the seat. The public ID and nickname identify a player on screen. Only a private credential can edit the profile or recover an active seat via `resume`. Changing devices or clearing data does not transfer access.

The client sends a profile credential with `create`, `join`, `match` and `cancel`. The bot list on creation accepts levels 0–3 and −1 for automatic selection. A seat count includes bots. A pending match request keeps its original identifier across restarts. A pending cancellation retries the cancellation. The server may return a seat if the table has already started.

Only the online build handles inbound links. For local tests, `vistokrat://join/<ticket>` delivers a single-use invitation. The host can issue one per vacant human seat via `invite`, or invalidate unused tickets via `revoke`. A guest sends only the ticket and their own admission credentials to the configured endpoint. Do not send profile or seat keys in a URI. The test scheme is not exclusive to the app. For verified HTTPS links set `VISTOKRAT_INVITE_HOST` to an owned hostname at build time, publish the package and signing certificate association at `/.well-known/assetlinks.json`, and verify it on the device. Setting the link host does not change the local server endpoint.

See [online play](docs/online-play.md) and [the configuration exchange format](docs/configurations.md). Imported settings cannot select an endpoint or supply credentials.

## Android entry points

The shared Flutter client starts in [lib/main.dart](lib/main.dart). It selects platform services through the interfaces in [lib/platform](lib/platform). The [Android adapters](lib/platform/android) connect to the [Kotlin host](android/app/src/main/kotlin/com/preferans/preferans). Other targets use silent audio, report nearby discovery as unavailable and skip seat restoration. Without a build reader, online requests fail with `build_unavailable` before connecting.

| Interface | Contract | Behavior if unavailable |
|---|---|---|
| [Audio](lib/platform/audio_output.dart) | Channel `preferans/table_audio`, play with a sound name and volume, stop | Play continues without the sound effect |
| [Nearby devices](lib/platform/nearby_radio.dart) | Channel `preferans/nearby`, commands and events for one table | The player sees an error. The app does not switch automatically to online play |
| [Saved seat and build](lib/platform/online_store.dart) | Channel `preferans/online-seat`, restore, remember, forget and version | Seat operations return a storage error. No silent fallback to a plaintext file. A missing version returns `build_unavailable` |
| [Log](lib/platform/native_engine.dart) | client.jsonl in the app support directory | The failed flag indicates an error. Commands and hands are excluded from the log |

## Android test updates

[Flutter](lib/app_updates.dart) calls [Android](android/app/src/main/kotlin/com/preferans/preferans/AppUpdates.kt) on channel `vistokrat/updates`. Methods `check`, `install` and `cancel` take no arguments. Only the public single-ABI `-local` build can install a GitHub update. The lab build checks status only. Build +32 needs a [manual upgrade](HOWTOINSTALL.md).

The [downloader](android/app/src/main/kotlin/com/preferans/preferans/UpdateDownload.kt) requests [status.json](https://github.com/Vistokrat/mobile/releases/latest/download/status.json) at startup and on manual checks. This request carries no game data, credentials or installed version. GitHub sees the IP address and the requested resource. Up to four HTTPS redirects are allowed among `github.com`, `release-assets.githubusercontent.com` and `objects.githubusercontent.com`.

| [Manifest](android/app/src/main/kotlin/com/preferans/preferans/UpdateStatus.kt) field | Contract |
|---|---|
| `schema`, `latest` | Integer `1` and a three-part version string such as `"0.1.16"` |
| `build`, `minimum` | Positive build numbers, with `minimum` ≤ `build`. A higher `build` offers an update. A higher `minimum` blocks entry to online play. |
| `maintenance` | Boolean. `true` blocks online entry. Offline play and Bluetooth are unaffected. |
| `apks` | Both `arm64-v8a` and `x86_64`. Each has lowercase `sha256` (64 hex digits), `bytes` (1–134217728) and the APK’s positive Android `versionCode`. |

The manifest is limited to 16384 bytes. Duplicate, missing and extra fields are invalid. Android builds the asset URL from the version, build and installed ABI. For example, tag `v0.1.16+33` uses `Vistokrat-0.1.16-local-33-arm64-v8a.apk` for ARM64. The manifest cannot supply a URL.

After the user chooses **Update**, Android checks that the downloaded size and SHA-256 match. The package ID, signer set and ABI must match the installed app. The version name must match the offer without a downgrade, the Android code must increase with the same ABI offset, and the device must meet the APK’s minimum SDK.

The [manifest permissions](android/app/src/main/AndroidManifest.xml) allow networking (`INTERNET`) and requesting installation (`REQUEST_INSTALL_PACKAGES`). The system installer gets temporary read access via a [private provider](android/app/src/main/res/xml/update_paths.xml). Android requires user confirmation. On app replacement and startup, cleanup targets only `pending-<digits>.apk` in the app’s `cache/vistokrat-updates/` directory. It leaves Downloads and saved games alone.

## Local server

The public APK has no game server configured. The lab build embeds the local CA through `PREF_ONLINE_ROOT`. On entry, the app refreshes missing GitHub status or a result older than five minutes. A failed refresh retains the last valid result in memory. Without any result, the server compatibility check still applies. GitHub status and the game server’s `POST /v2/status` are separate checks.

The app reads the Android package version and queries the loaded Rust library. Engine 0.1.1+2 supports `compatibility`. With 0.1.0 the app reads the engine number via `logs` in a new empty temporary directory. It never opens the player's database for this check.

Of builds with a suffix, only `0.1.1+2` maps to `0.1.1` on the wire. Diagnostics retain the full number. Unknown suffixes prevent the request.

Every request, including resume, sends `X-Vistokrat-App` (0.1.16), `X-Vistokrat-Engine` (0.1.1 or 0.1.0), `X-Vistokrat-Protocol` (2) and `X-Vistokrat-Rules` (1). On success the [client](lib/online_version.dart) checks the protocol, rule edition and server compatibility identifier 0.1.1. It expects `X-Vistokrat-Update` to be `current` for 0.1.1 or `recommended` for 0.1.0. Players may dismiss the recommendation. This metadata establishes interoperability. It cannot authenticate an APK.

Before each operation, including recovery, the [transport](lib/platform/online_io.dart) sends an anonymous `POST /v2/status` with `{}`. The response must declare `X-Vistokrat-Server` = `0.3.0`, `X-Vistokrat-Engine-Build` = `0.1.1+2` and feature versions. Routes `friends` and `pulse` need `Friends` 1. Route `messages` also needs `Chat` 1. Route `fill` needs `Fill` 1. All feature headers use the `X-Vistokrat-` prefix. A failed preflight stops the operation before sending credentials or text. The server still accepts 0.1.15 for base play. Protocols and storage formats are checked separately from build numbers.

When creating a room the server pins the complete Sochi preset and its edition. Rejoining and dealing again keep the original settings. The server refuses legacy requests and incompatible versions with HTTP 426 before assigning a seat. Stopping the server ends its temporary rooms.

[OnlineApi](lib/online_api.dart) manages the seat and validates snapshots. The [transport](lib/platform/online_io.dart) sends JSON via POST to `https://127.0.0.1:18655/v2/` through ADB reverse. For `create`, the client sends seats, target and a unique request ID for this attempt. A sample payload is `{"seats":3,"target":10,"request":"0123456789abcdef0123456789abcdef"}`. The response includes a six-digit room code as a string, a zero-based seat index and a private token. Requests to act include rev, generation and the id of a legal action. See server/ICD.md for server and voting errors.

The game transport trusts only the lab CA. Redirects are disabled. The response limit is 65 536 bytes and the request timeout is 9 seconds. A late response cannot restore a seat after the session closes. A join retry after a lost response reuses the same request ID. The [transport tests](test/platform_online_test.dart) and [UI tests](test/online_ui_test.dart) cover refusal cases.

## Portability

iOS and Windows require a native Rust build, a library loader, secure storage, and audio and radio adapters. The web client would need conditional imports in place of direct dart:io imports, a different transport and a WebAssembly or server-side engine. Current Windows checks exercise the DLL. There are no finished apps for these platforms yet.

For a breaking change, define the migration path first and update the provider and consumer ICDs. Test both formats, the error for an unsupported version and opening a saved game after an in-place upgrade.
