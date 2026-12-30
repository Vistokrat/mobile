# Vistokrat client contracts

**English** · [Русский](ICD.ru.md)

The release combination under test is mobile `v0.1.15+32`, engine `v0.1.1+2` and server `v0.2.1`. The Vistokrat rename keeps the Android application ID `com.preferans.preferans` and Dart package name `preferans`. The client version, API version and game revision advance independently.

## UI and engine

[Engine.call](lib/engine.dart) accepts a JSON object. The [native adapter](lib/platform/native_engine.dart) obtains the app’s private directory and calls [dispatch](lib/bridge/api.dart) through flutter_rust_bridge 2.12.0. Use the preferans_engine package specified in [engine.rev](engine.rev). An ABI change requires updating both the Rust and Dart sides of the bridge together.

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

## Local server

The app reads the Android package version and queries the loaded Rust library. Engine 0.1.1+2 supports `compatibility`. With 0.1.0 the app reads the engine number via `logs` in a new empty temporary directory. It never opens the player's database for this check.

Of builds with a suffix, only `0.1.1+2` maps to `0.1.1` on the wire. Diagnostics retain the full number. Unknown suffixes prevent the request.

Every request, including resume, sends `X-Vistokrat-App` (0.1.15), `X-Vistokrat-Engine` (0.1.1 or 0.1.0), `X-Vistokrat-Protocol` (2) and `X-Vistokrat-Rules` (1). On success the [client](lib/online_version.dart) checks the protocol, rule edition and server compatibility identifier 0.1.1. It expects `X-Vistokrat-Update` to be `current` for 0.1.1 or `recommended` for 0.1.0. Players may dismiss the recommendation. This metadata establishes interoperability. It cannot authenticate an APK.

When creating a room the server pins the complete Sochi preset and its edition. Rejoining and dealing again keep the original settings. The server refuses legacy requests and incompatible versions with HTTP 426 before assigning a seat. Stopping the server ends its temporary rooms.

[OnlineApi](lib/online_api.dart) manages the seat and validates snapshots. The [transport](lib/platform/online_io.dart) sends JSON via POST to `https://127.0.0.1:18655/v2/` through ADB reverse. For `create`, the client sends seats, target and a unique request ID for this attempt. A sample payload is `{"seats":3,"target":10,"request":"0123456789abcdef0123456789abcdef"}`. The response includes a six-digit room code as a string, a zero-based seat index and a private token. Requests to act include rev, generation and the id of a legal action. See server/ICD.md for server and voting errors.

The client trusts only the certificate specified in the test build. Redirects are disabled. The response limit is 65 536 bytes and the request timeout is 9 seconds. A late response cannot restore a seat after the session closes. A join retry after a lost response reuses the same request ID. The [transport tests](test/platform_online_test.dart) and [UI tests](test/online_ui_test.dart) cover refusal cases.

## Portability

iOS and Windows require a native Rust build, a library loader, secure storage, and audio and radio adapters. The web client would need conditional imports in place of direct dart:io imports, a different transport and a WebAssembly or server-side engine. Current Windows checks exercise the DLL. There are no finished apps for these platforms yet.

For a breaking change, define the migration path first and update the provider and consumer ICDs. Test both formats, the error for an unsupported version and opening a saved game after an in-place upgrade.
