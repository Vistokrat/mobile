# Install and test Vistokrat for Android

**English** · [Русский](HOWTOINSTALL.ru.md)

## First install or upgrade from +32

**Install +35 manually over +32.** Build +32 has no in-app updater (build +33 can update to +35 in-app). The public test APK supports offline play and Bluetooth on 64-bit Android 7.0 (API 24) or later. It has no game server configured.

1. Open [release v0.1.16+35](https://github.com/Vistokrat/mobile/releases/tag/v0.1.16%2B35). Most phones use `Vistokrat-0.1.16-local-35-arm64-v8a.apk`. For an x86_64 emulator use `Vistokrat-0.1.16-local-35-x86_64.apk`. Check with `adb -s SERIAL shell getprop ro.product.cpu.abilist` if unsure.
2. Verify the file against `SHA256SUMS` and the signing certificate against the release notes. For an update, use the same architecture and signer as the installed app.
3. Open the APK on the device and confirm installation in Android, or use `adb -s SERIAL install -r APK` with the device serial and file path. If Android refuses the update, keep the installed game and its data. To reproduce +32, use client `v0.1.15+32` and engine `v0.1.1+2` on a separate device.

## In-app test updates from +33

At startup the app checks [status.json](https://github.com/Vistokrat/mobile/releases/latest/download/status.json) on GitHub in the background. You can also open **Profile & stats → Check for updates**. Offline play and Bluetooth remain available if the check fails.

- **Later** skips the download. **Update** requests the matching APK. On Android 8 or later, if prompted, allow installs from this source for Vistokrat, return and tap **Update** again. You can revoke this permission afterwards.
- **Cancel** stops a download. If verification succeeds, Android asks you to confirm installation. If verification fails, the installer stays closed.
- GitHub receives normal HTTPS request data such as your IP address. The download URL identifies the release and architecture. The updater sends no profile, messages, credentials or saved games.
- After replacement or on the next launch the updater cleans up its own temporary APKs in the app cache. Files you downloaded manually, including APKs in Downloads, stay where you saved them.

## Test the interface only

Install Git, Flutter 3.50.4 with its bundled Dart SDK and Python 3.11 or later. Start in an empty directory. If you already have this version of mobile, skip the clone and change to that directory.

```sh
git clone --branch v0.1.16+35 https://github.com/Vistokrat/mobile.git mobile
cd mobile
flutter --version
flutter pub get --enforce-lockfile
flutter analyze --no-pub lib test
flutter test --no-pub test/startup_test.dart test/platform_audio_test.dart test/platform_nearby_test.dart test/platform_online_test.dart test/app_updates_test.dart
python -B -m unittest discover -s test -p test_build.py
```

These checks run on a computer without a phone, Docker or a server. Building an app with a playable table also requires the native library.

## Build the APK

Use JDK 21, Gradle 9.9.4, AGP 9.5.3, Kotlin 2.5.0, Android SDK 36, Build Tools 36.0.0, NDK 28.2.13676358, Rust with rustup and cargo-ndk 4.1.2. Set ANDROID_HOME and install the SDK components through Android Studio. Check `flutter doctor -v`. In PowerShell, run the following from mobile.

```powershell
$tag = (Get-Content engine.rev -Raw).Trim()
git clone --branch $tag --depth 1 https://github.com/Vistokrat/engine.git ../engine
rustup target add aarch64-linux-android x86_64-linux-android
cargo install cargo-ndk --version 4.1.2 --locked
python -B tool/build_local.py --check-only
python -B tool/build_local.py --local-test
```

The script builds one APK per architecture. If you invoke Gradle directly for a release build, pass both `-Ptarget-platform=android-arm64,android-x64` and `-Psplit-per-abi=true`. Gradle checks both native libraries against the pinned engine.

On Linux, use `tag=$(cat engine.rev)` as the first command. If you already have a working copy of the engine, preserve local changes and check out the required tag in a separate clean directory. The script checks the package name and version. For exact reproducibility, also verify the commit behind the tag. The Android version comes from pubspec.yaml. The first build may need to download dependencies. Once installed, the standard APK runs offline.

For an ARM64 phone, install `build/local-apks/app-local-arm64-v8a-release.apk`. For x86_64, replace the APK filename in the install command. Check the test device’s serial number first.

```powershell
adb devices
adb -s SERIAL install -r build/local-apks/app-local-arm64-v8a-release.apk
adb -s SERIAL shell am start -n com.preferans.preferans/.MainActivity
```

These local test APKs use a debug signing key. An in-place upgrade that retains data requires the same signature and a compatible versionCode. An APK built on another computer or a temporary runner may fail to install over your game. Keep the existing app and its saves installed. To test rollback, build the previous tag with its matching engine and use a separate emulator. Reverse data migration is not guaranteed.

## Release signing

By default, `python -B tool/build_local.py` builds a release. Supply `VISTOKRAT_RELEASE_STORE_FILE` (absolute path outside the mobile checkout), `VISTOKRAT_RELEASE_STORE_PASSWORD`, `VISTOKRAT_RELEASE_KEY_ALIAS`, `VISTOKRAT_RELEASE_KEY_PASSWORD` and `VISTOKRAT_RELEASE_CERT_SHA256` (the trusted certificate fingerprint from an independent source, 64 hex digits, optional colons) in the protected build environment. Keep them out of source control and command lines. Gradle verifies the certificate and rejects Android debug signing. Missing inputs stop the release. `--check-only` checks metadata without accessing keys.

The `local` flavor uses a debug signature. Only public, single-ABI `-local` test APKs can download and install updates from within the game. Store distribution requires a separate production signature.

## Prepare GitHub test release assets

Put exactly two public APKs in a staging directory using the filenames in step 1. Replace `DIRECTORY` with that directory and `SIGNER_SHA256` with the approved test signing certificate’s SHA-256 from an independent source. Put the Android SDK Build Tools on PATH or specify `--aapt2` and `--apksigner` with their paths.

```sh
python -B tool/release_status.py DIRECTORY --latest 0.1.16 --build 35 --minimum 33 --signer-sha256 SIGNER_SHA256
```

The script verifies both APKs and writes `status.json` beside them. Generate `SHA256SUMS` separately using the final filenames. Attach all four files to the same release and verify that the GitHub `latest` link serves this manifest. Use `--maintenance` only to pause online entry. The minimum applies to online play, so offline players can postpone an update.

## Online play on a local server

Use client `0.1.16+35`, server `0.3.0` and engine `0.1.1+2`. Finish open games before updating the server. **Room details** in the table menu shows both engine versions and the rule edition.

Place server, mobile and engine in sibling directories. Start Compose as described in `server/HOWTOINSTALL.md`. From mobile, run `python -B ../server/lab_check.py --project vistokrat --apk` with the same project name you passed to Compose with `-p`. If you already have the lab’s public CA certificate in JSON, use this alternative build command.

```powershell
python -B tool/build_local.py --local-test --config ../online-public.json
```

For either build method, install the matching APK from `build/local-apks/` on each test device, run `adb -s SERIAL reverse tcp:18655 tcp:18655` for each one and open [Play online](docs/online-play.md). Remove that rule afterwards with `adb -s SERIAL reverse --remove tcp:18655`.

Keep the lab build private. It checks GitHub status but cannot download or install a public APK through the updater. To upgrade the lab, rebuild with its CA and install manually.

## Debugging

For the full Windows test suite with the DLL, run these commands from mobile.

```powershell
python -B tool/build_local.py --check-only
cargo build --manifest-path ../engine/Cargo.toml --lib --locked --target-dir ../engine/target
flutter test --no-pub --concurrency=1
```

For an x86_64 debug session, run the following.

```powershell
$jniLibs = Join-Path $PWD 'android/app/src/main/jniLibs'
Push-Location ../engine
cargo ndk --platform 24 -t x86_64 -o $jniLibs build --lib --locked
Pop-Location
flutter run --no-pub -d SERIAL --dart-define=PREFERANS_DIAGNOSTICS=true
```

On ARM64, use `-t arm64-v8a`. In the debug build, open **Diagnostics** («Диагностика») from the menu. For system messages, run `adb -s SERIAL logcat --pid=PID` using the PID from `adb -s SERIAL shell pidof com.preferans.preferans`. Keep databases, sessions, private hands and complete logs out of public reports.

On Linux, run these commands from `mobile` to include the Rust integration tests. A missing shared library must fail this run.

```bash
cargo build --manifest-path ../engine/Cargo.toml --target-dir ../engine/target --lib --locked
flutter test --no-pub --concurrency=1 --dart-define=VISTOKRAT_TEST_NATIVE=true \
  --file-reporter json:build/host-tests.json test/*_test.dart
jq -sre -f tool/ci_native.jq build/host-tests.json
flutter test --no-pub --dart-define=PREF_ONLINE_ROOT=widget-test-only test/online_ui_test.dart
```

Install `jq` to check the report. The query requires successful completion of the scenarios in [ci_native.jq](tool/ci_native.jq). Skipped tests do not count. The final command exercises the online UI with a test double. The `widget-test-only` value cannot connect to a server.

## GitHub Actions

The [Mobile workflow](.github/workflows/mobile.yml) runs on Ubuntu for pushes, pull requests and manual runs. It checks out the engine pinned in `engine.rev` and server `v0.3.0`, checks versions and bridge metadata, runs Flutter and native tests and plays a deal against a local Docker server. An incompatible CA must fail before admission.

Pull requests and manual runs on the default branch also check Android lint, release signing refusal, APK permissions and native libraries. To keep the test APKs, select **Actions → Mobile → Run workflow** on the default branch. The `vistokrat-android-test` artifact contains both APKs, `SHA256SUMS` and the mobile and engine commit IDs for three days. Publishing a release with [status.json and the named APKs](ICD.md) is a separate step. The workflow does not deploy to stores or servers.

Add the Android SDK Build Tools directory containing `apksigner` to PATH. The release script checks both APKs for freshness and verifies each signer fingerprint. Update both sides of Flutter Rust Bridge together when switching engines.
