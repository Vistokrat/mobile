"""Verify Gradle's JNI inputs or the local split APKs produced by CI."""
import argparse
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
from zipfile import ZipFile

from build_local import ENGINE, LOCAL_ABIS, MOBILE, SIGNING, check_android_floor, check_engine

LIB = "libpreferans_engine.so"
TARGETS = {"android-arm": "armeabi-v7a", "android-arm64": "arm64-v8a", "android-x64": "x86_64"}
MACHINES = {"armeabi-v7a": (1, 40), "arm64-v8a": (2, 183), "x86_64": (2, 62)}
EXPORTS = {"frb_get_rust_content_hash", "frb_pde_ffi_dispatcher_primary"}


def check_elf(blob, abi, name):
    bits, cpu = MACHINES[abi]
    if (len(blob) < 52 or blob[:6] != b"\x7fELF" + bytes([bits, 1]) or
            int.from_bytes(blob[16:18], "little") != 3 or
            int.from_bytes(blob[18:20], "little") != cpu):
        raise SystemExit(f"Wrong ELF ABI for {abi}/{name}")


def check_jni(profile, platforms):
    release = profile == "release"
    source = MOBILE / "android/app/src" / ("release" if release else "main") / "jniLibs"
    if release:
        if not platforms or set(platforms.split(",")) != {"android-arm64", "android-x64"}:
            raise SystemExit("Release requires -Ptarget-platform=android-arm64,android-x64")
        abis = LOCAL_ABIS
    elif platforms:
        if not set(platforms.split(",")) <= TARGETS.keys():
            raise SystemExit("Unsupported Android target platform")
        abis = tuple(TARGETS[name] for name in platforms.split(","))
    else:
        abis = tuple(TARGETS.values())
    libraries = {abi: source / abi / LIB for abi in abis}
    for abi, path in libraries.items():
        if not path.is_file() or path.is_symlink():
            raise SystemExit(f"Missing native engine for {abi}. Build the Android Rust libraries first.")
        with path.open("rb") as lib:
            check_elf(lib.read(64), abi, LIB)

    # Cargo checks its own incremental inputs. Never refresh the candidate in
    # place: a direct Gradle invocation must refuse a stale staged library.
    env = {k: v for k, v in os.environ.items() if k not in SIGNING}
    with tempfile.TemporaryDirectory(prefix="verify-jni-") as work:
        command = ["cargo", "ndk", "--platform", "24"]
        for abi in abis:
            command.extend(["-t", abi])
        command.extend(["-o", work, "build", "--lib", "--locked", "--offline"])
        if release:
            command.append("--release")
        subprocess.run(command, cwd=ENGINE, check=True, env=env)
        for abi, path in libraries.items():
            if path.read_bytes() != (Path(work) / abi / LIB).read_bytes():
                raise SystemExit(f"Stale Android engine for {abi}. Rebuild with cargo ndk or build_local.py.")
            print(f"{abi}: JNI matches the locked {profile} engine")


def check_split(path, abi):
    with ZipFile(path) as apk:
        names = apk.namelist()
        targets = {p.split("/")[1] for p in names if p.startswith("lib/") and p.endswith(".so")}
        if targets != {abi} or "assets/flutter_assets/kernel_blob.bin" in names or apk.testzip():
            raise SystemExit(f"Expected an intact split AOT APK for {abi}")
        check_android_floor(path)
        for lib in ("libflutter.so", "libapp.so", LIB):
            entry = f"lib/{abi}/{lib}"
            if names.count(entry) != 1:
                raise SystemExit(f"Expected exactly one {entry}")
            with apk.open(entry) as stream:
                check_elf(stream.read(64), abi, lib)

        # A name in a string table or an undefined import is not a bridge export.
        with tempfile.TemporaryDirectory(prefix="verify-apk-") as work:
            engine = Path(work) / LIB
            with apk.open(f"lib/{abi}/{LIB}") as source, engine.open("wb") as target:
                shutil.copyfileobj(source, target)
            report = subprocess.check_output(["readelf", "--wide", "--dyn-syms", engine], text=True)
            symbols = (line.split() for line in report.splitlines())
            exports = {row[7] for row in symbols if len(row) >= 8 and
                       row[3:6] == ["FUNC", "GLOBAL", "DEFAULT"] and row[6].isdigit()}
            if not EXPORTS <= exports:
                raise SystemExit(f"Missing Flutter bridge exports for {abi}: {sorted(EXPORTS - exports)}")
        print(f"{abi}: split APK, ELF ABI and Flutter bridge exports OK")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--jni", choices=("debug", "release"))
    mode.add_argument("--apks", action="store_true")
    parser.add_argument("--platforms", default="")
    args = parser.parse_args()
    check_engine()
    if args.jni:
        check_jni(args.jni, args.platforms)
    else:
        for abi in LOCAL_ABIS:
            check_split(MOBILE / f"build/local-apks/app-local-{abi}-release.apk", abi)


if __name__ == "__main__":
    main()
