"""Build signed Android releases or explicit local test APKs from sibling checkouts."""
import argparse
import base64
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tomllib
from zipfile import is_zipfile

MOBILE = Path(__file__).resolve().parents[1]
ENGINE = MOBILE.parent / "engine"
SIGNING = tuple("VISTOKRAT_RELEASE_" + field for field in (
    "STORE_FILE", "STORE_PASSWORD", "KEY_ALIAS", "KEY_PASSWORD", "CERT_SHA256"))
LOCAL_ABIS = ("arm64-v8a", "x86_64")


def local_outputs():
    # Flutter changed the order of the ABI and flavor in split APK names.
    output = MOBILE / "build/app/outputs/flutter-apk"
    return {abi: (output / f"app-{abi}-local-release.apk",
                  output / f"app-local-{abi}-release.apk") for abi in LOCAL_ABIS}


def apk_stamp(path):
    if path.is_symlink() or not path.is_file():
        return None
    info = path.stat()
    return info.st_ino, info.st_size, info.st_mtime_ns, info.st_ctime_ns


def check_android_floor(apk):
    """Check the merged APK, including any requirements from Android plugins."""
    home = os.environ.get("ANDROID_HOME") or os.environ.get("ANDROID_SDK_ROOT")
    if not home and os.name == "nt" and os.environ.get("LOCALAPPDATA"):
        home = Path(os.environ["LOCALAPPDATA"]) / "Android/Sdk"
    executable = "aapt2.exe" if os.name == "nt" else "aapt2"
    aapt = Path(home) / "build-tools/36.0.0" / executable if home else None
    if aapt is None or not aapt.is_file():
        raise SystemExit("Set ANDROID_HOME to the SDK with build-tools 36.0.0 (aapt2).")
    report = subprocess.check_output(
        [aapt, "dump", "badging", apk], text=True, encoding="utf-8", timeout=30,
        env={k: v for k, v in os.environ.items() if k not in SIGNING})
    # Build-tools releases use either label. targetSdkVersion is a different field.
    floors = re.findall(r"^(?:sdkVersion|minSdkVersion):(.*)$", report, re.MULTILINE)
    if floors != ["'24'"]:
        raise SystemExit(f"{apk.name}: expected exactly one minSdk 24 (Android 7.0)")
    print(f"{apk.name}: minSdk 24 (Android 7.0)")


def collect_local_apks(previous):
    selected = {}
    for abi, paths in local_outputs().items():
        changed = [p for p in paths if apk_stamp(p) not in (None, previous[p])]
        if len(changed) != 1 or not is_zipfile(changed[0]):
            raise SystemExit(f"Expected one fresh local APK for {abi}. Rebuild from clean outputs.")
        check_android_floor(changed[0])
        selected[abi] = changed[0]
    target = MOBILE / "build/local-apks"
    target.mkdir(parents=True, exist_ok=True)
    for abi, source in selected.items():
        shutil.copyfile(source, target / f"app-local-{abi}-release.apk")


def release_outputs():
    return [MOBILE / f"build/app/outputs/flutter-apk/app-{abi}-release.apk"
            for abi in LOCAL_ABIS]


def verify_release_apks(previous, pin, env):
    signer = shutil.which("apksigner")
    if not signer:
        raise SystemExit("Add the Android SDK build-tools directory with apksigner to PATH.")
    for path in release_outputs():
        if apk_stamp(path) in (None, previous[path]) or not is_zipfile(path):
            raise SystemExit(f"Expected a fresh release APK: {path.name}")
        report = subprocess.run([signer, "verify", "--print-certs", str(path)],
                                capture_output=True, text=True, env=env, check=True)
        certs = re.findall(r"^Signer #\d+ certificate SHA-256 digest: ([0-9a-fA-F]{64})\s*$",
                           report.stdout, re.M)
        if len(certs) != 1 or certs[0].lower() != pin.replace(":", "").lower():
            raise SystemExit(f"Unexpected signing certificate: {path.name}")
        check_android_floor(path)


def check_release_signing(env):
    if any(not env.get(key, "").strip() for key in SIGNING):
        raise SystemExit("Release signing requires all VISTOKRAT_RELEASE_* settings. "
                         "For a test APK use --local-test.")
    store = Path(env["VISTOKRAT_RELEASE_STORE_FILE"])
    alias = env["VISTOKRAT_RELEASE_KEY_ALIAS"]
    pin = env["VISTOKRAT_RELEASE_CERT_SHA256"].replace(":", "")
    if (not store.is_absolute() or not store.is_file() or store.resolve().is_relative_to(MOBILE)
            or store.name.lower() == "debug.keystore" or alias.lower() == "androiddebugkey"
            or not re.fullmatch(r"[a-fA-F0-9]{64}", pin)):
        raise SystemExit("Require an external non-debug release key and certificate SHA-256.")


def version():
    manifest = (MOBILE / "pubspec.yaml").read_text(encoding="utf-8")
    match = re.search(r"^version:\s*(\d+\.\d+\.\d+)\+([1-9]\d*)\s*$", manifest, re.M)
    if not match:
        raise SystemExit("Expected a Flutter version with a positive build number")
    return match.groups()


def check_engine():
    wanted = (MOBILE / "engine.rev").read_text(encoding="ascii").strip()
    source = ENGINE / "Cargo.toml"
    if not source.is_file():
        raise SystemExit("Missing ../engine/Cargo.toml. Check out engine " + wanted)
    cargo = tomllib.loads(source.read_text(encoding="utf-8"))
    package = cargo["package"]
    if package["name"] != "preferans_engine" or "v" + package["version"] != wanted:
        raise SystemExit("Incompatible engine. Expected preferans_engine " + wanted)
    def field(path, pattern):
        hits = re.findall(pattern, path.read_text(encoding="utf-8"), re.M) if path.is_file() else []
        if len(hits) != 1:
            raise SystemExit(f"Missing or ambiguous bridge metadata in {path.name}")
        return hits[0]

    rust = ENGINE / "src/frb_generated.rs"
    dart = MOBILE / "lib/bridge/frb_generated.dart"
    frb = field(MOBILE / "pubspec.yaml", r"^\s*flutter_rust_bridge:\s*([\d.]+)\s*$")
    if (cargo["dependencies"].get("flutter_rust_bridge") != "=" + frb or
            field(rust, r'FLUTTER_RUST_BRIDGE_CODEGEN_VERSION: &str = "([\d.]+)";') != frb or
            field(dart, r"get codegenVersion => '([\d.]+)';") != frb or
            field(rust, r"FLUTTER_RUST_BRIDGE_CODEGEN_CONTENT_HASH: i32 = (-?\d+);") !=
            field(dart, r"get rustContentHash => (-?\d+);")):
        raise SystemExit("Incompatible Flutter Rust Bridge. Regenerate both sides together.")
    print("Engine manifest and bridge match " + wanted)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--local-test", action="store_true", help="Build the debug-signed local flavor")
    parser.add_argument("--config", type=Path, help="Local public CA JSON from the test server")
    parser.add_argument("--build-number", type=int, help="Override the local test build number")
    parser.add_argument("--check-only", action="store_true")
    parser.add_argument("--tag", help="Check the mobile release tag against pubspec.yaml")
    args = parser.parse_args()
    name, number = version()
    if args.tag and args.tag != f"v{name}+{number}":
        raise SystemExit("Mobile tag does not match pubspec.yaml")
    check_engine()
    if args.build_number is not None:
        if not (args.local_test or args.config is not None) or args.tag:
            parser.error("--build-number is only valid for an untagged local test APK")
        if not 1 <= args.build_number <= 999:
            parser.error("build number must be between 1 and 999")
        number = str(args.build_number)
    env = os.environ.copy()
    env.pop("PREF_LOCAL_ONLINE", None)
    env.pop("PREF_ANDROID_TEST_APK", None)
    signing = {key: env.pop(key) for key in SIGNING if key in env}
    extra = []
    local = args.local_test or args.config is not None
    if local:
        if args.tag:
            parser.error("release tags cannot be used with a local test APK")
        name += "-local"
        extra.extend(["--flavor", "local"])
    if args.config:
        config = args.config.resolve(strict=True)
        obj = json.loads(config.read_text(encoding="utf-8-sig"))
        if not isinstance(obj, dict) or set(obj) != {"PREF_ONLINE_ROOT"}:
            parser.error("expected a single public CA")
        ca = base64.b64decode(obj["PREF_ONLINE_ROOT"], validate=True).strip()
        if not re.fullmatch(rb"-----BEGIN CERTIFICATE-----\s+[A-Za-z0-9+/=\r\n]+\s+-----END CERTIFICATE-----", ca):
            parser.error("expected a PEM certificate")
        extra.append("--dart-define-from-file=" + str(config))
    print(f"Android {name}+{number}")
    if args.check_only:
        return
    if not local:
        check_release_signing(signing)
    flutter = shutil.which("flutter")
    if not flutter:
        raise SystemExit("Flutter SDK missing")
    subprocess.run([flutter, "--no-version-check", "pub", "get", "--enforce-lockfile"],
                   cwd=MOBILE, env=env, check=True)
    subprocess.run(["cargo", "ndk", "--platform", "24", "-t", "arm64-v8a", "-t", "x86_64",
                    "-o", str(MOBILE / "android/app/src/release/jniLibs"), "build", "--lib",
                    "--release", "--locked"], cwd=ENGINE, env=env, check=True)
    build_env = env.copy()
    if local:
        build_env["PREF_ANDROID_TEST_APK"] = "1"
        previous = {p: apk_stamp(p) for paths in local_outputs().values() for p in paths}
        if args.config:
            build_env["PREF_LOCAL_ONLINE"] = "1"
    else:
        previous = {p: apk_stamp(p) for p in release_outputs()}
        build_env.update(signing)
    subprocess.run([flutter, "--no-version-check", "build", "apk", "--release", "--no-pub",
                    "--split-per-abi", "--target-platform", "android-arm64,android-x64",
                    "--build-name=" + name, "--build-number=" + number, *extra],
                   cwd=MOBILE, env=build_env, check=True)
    if local:
        collect_local_apks(previous)
    else:
        verify_release_apks(previous, signing["VISTOKRAT_RELEASE_CERT_SHA256"], env)


if __name__ == "__main__":
    main()
