# Install and test Vistokrat for Android

**English** · [Русский](HOWTOINSTALL.ru.md)

## Test the interface only

Install Git, Flutter 3.50.4 with Dart 3.14.4, and Python 3.11 or later. Start in an empty directory. If you already have a local copy of mobile, skip the clone and change to that directory.

```sh
git clone https://github.com/Vistokrat/mobile.git mobile
cd mobile
flutter --version
flutter pub get --enforce-lockfile
flutter analyze --no-pub lib test
flutter test --no-pub test/startup_test.dart test/platform_audio_test.dart test/platform_nearby_test.dart test/platform_online_test.dart
python -B -m unittest discover -s test -p test_build.py
```

These checks run on a computer without a phone, Docker or a server. Building an app with a playable table also requires the native library.

## Build the APK

Use JDK 21, Gradle 9.9.4, AGP 9.1.1, Kotlin 2.4.21, Android SDK 36, Build Tools 36.0.0, NDK 28.2.13676358, Rust with rustup and cargo-ndk 4.1.2. Set ANDROID_HOME and install the SDK components through Android Studio. Check `flutter doctor -v`. In PowerShell, run the following from mobile.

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

Only `--local-test` and `--config` select the debug-signed `local` flavor. Keep these APKs out of public releases. The test server certificate can only be bundled in a local test build.

## Online play on a local server

Use client 0.1.15 and server 0.2.0 with engine 0.1.1. If the `v0.1.1` tag is unavailable, build from the local engine directory at that version. Finish open games before updating the server. Open “О комнате” in the table menu to see the two engine versions and the rule edition.

Clone server alongside mobile and engine. After starting Compose as described in server/HOWTOINSTALL.md, run `python -B ../server/lab_check.py --project vistokrat --apk` from mobile. The `--project` value must match the Compose `-p` value. For the older example in server/LINUX.md, use `preferans-855e-qa` instead. If you already have a JSON file with the test server’s public certificate, you can instead run these commands from mobile.

```powershell
python -B tool/build_local.py --config ../online-public.json
adb -s SERIAL reverse tcp:18655 tcp:18655
```

Install the APK again and open **Play online** («Играть онлайн»). The server stays local. When finished, remove only this forwarding rule with `adb -s SERIAL reverse --remove tcp:18655`. The certificate file is excluded from the source tree.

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

## GitHub Actions

On push and pull request events, the [workflow](.github/workflows/mobile.yml) checks the version, runs the analyzer and executes the top-level portable tests. Run the full suite with the DLL and golden images separately on Windows. To build APKs, select Actions → Mobile → Run workflow and choose the default branch. The job checks out the same organization’s public engine at the tag in engine.rev and verifies the package version. It needs no separate access token. The build stops if the tag is unavailable or the version differs. Test APKs, checksums and commit IDs are retained for three days. The workflow does not deploy to stores or servers.

Add the Android SDK Build Tools directory containing `apksigner` to PATH. The release script checks both APKs for freshness and verifies each signer fingerprint. Update both sides of Flutter Rust Bridge together when switching engines.
