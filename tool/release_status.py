"""Verify both public Vistokrat APKs and atomically write status.json beside them."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile


ABIS = ("arm64-v8a", "x86_64")
VERSION = r"(?:0|[1-9][0-9]{0,8})(?:[.](?:0|[1-9][0-9]{0,8})){2}"
MAX_INT = 2147483647
MAX_BYTES = 134217728


def report(tool, *args):
    env = {k: v for k, v in os.environ.items() if not k.startswith("VISTOKRAT_RELEASE_")}
    return subprocess.check_output([tool, *args], encoding="utf-8", timeout=60, env=env)


def inspect(apk, abi, args):
    if apk.is_symlink() or not apk.is_file():
        raise ValueError(f"{apk.name}: expected a regular file")
    before = apk.stat()
    if not 1 <= before.st_size <= MAX_BYTES:
        raise ValueError(f"{apk.name}: invalid size")
    certs = report(args.apksigner, "verify", "--print-certs", apk)
    digests = re.findall(r"^Signer #[0-9]+ certificate SHA-256 digest: (.*)$", certs, re.M)
    if [d.lower() for d in digests] != [args.signer_sha256]:
        raise ValueError(f"{apk.name}: unexpected signer")

    badging = report(args.aapt2, "dump", "badging", apk)
    packages = re.findall(r"^package: (.*)$", badging, re.M)
    if len(packages) != 1:
        raise ValueError(f"{apk.name}: missing or ambiguous package")
    fields = re.findall(r"(?:^| )(name|versionCode|versionName)='([^']*)'", packages[0])
    codes = [v for k, v in fields if k == "versionCode"]
    if (len(codes) != 1 or not re.fullmatch(r"[1-9][0-9]{0,9}", codes[0])
            or int(codes[0]) > MAX_INT or len(fields) != 3 or dict(fields) != {
                "name": "com.preferans.preferans", "versionCode": codes[0],
                "versionName": args.latest + "-local"}):
        raise ValueError(f"{apk.name}: wrong package or version")
    if re.findall(r"^(?:sdkVersion|minSdkVersion):(.*)$", badging, re.M) != ["'24'"]:
        raise ValueError(f"{apk.name}: expected minSdk 24")
    if re.findall(r"^native-code:\s*(.*)$", badging, re.M) != [f"'{abi}'"]:
        raise ValueError(f"{apk.name}: wrong ABI")

    resources = report(args.aapt2, "dump", "resources", apk)
    for key, expected in (("build_number", str(args.build)), ("update_channel", "public")):
        pattern = rf'^ *resource 0x[0-9a-fA-F]+ string/vistokrat_{key} *\n +\(\) "([^"\n]*)" *$'
        if re.findall(pattern, resources, re.M) != [expected]:
            raise ValueError(f"{apk.name}: expected vistokrat_{key}={expected}")
    with apk.open("rb") as stream:
        digest = hashlib.file_digest(stream, "sha256").hexdigest()
    after = apk.stat()
    if (not os.path.samestat(before, after) or before.st_size != after.st_size
            or before.st_mtime_ns != after.st_mtime_ns or apk.is_symlink()):
        raise ValueError(f"{apk.name}: file changed during verification")
    return {"sha256": digest, "bytes": before.st_size, "versionCode": int(codes[0])}


def generate(args):
    if not re.fullmatch(VERSION, args.latest) or not 1 <= args.minimum <= args.build <= MAX_INT:
        raise ValueError("Expected major.minor.patch and 1 <= minimum <= build <= 2147483647")
    if not re.fullmatch(r"(?:[a-fA-F0-9]{64}|(?:[a-fA-F0-9]{2}:){31}[a-fA-F0-9]{2})",
                        args.signer_sha256):
        raise ValueError("Expected a SHA-256 certificate fingerprint")
    args.signer_sha256 = args.signer_sha256.replace(":", "").lower()
    root = args.directory
    if root.is_symlink() or not root.is_dir():
        raise ValueError("Expected a release directory")
    root = root.resolve()
    if os.name == "nt" and re.search(r"[&|<>^%!()]", str(root)):
        raise ValueError("Unsafe release path for apksigner.bat")
    paths = {abi: root / f"Vistokrat-{args.latest}-local-{args.build}-{abi}.apk" for abi in ABIS}
    if {p.name for p in root.iterdir() if p.suffix.lower() == ".apk"} != {p.name for p in paths.values()}:
        raise ValueError("Expected exactly the two public APK filenames for this release")
    target = root / "status.json"
    if target.is_symlink():
        raise ValueError("Refusing a linked status.json")
    apks = {abi: inspect(path, abi, args) for abi, path in paths.items()}
    status = {"schema": 1, "latest": args.latest, "build": args.build,
              "minimum": args.minimum, "maintenance": args.maintenance, "apks": apks}
    with tempfile.NamedTemporaryFile(dir=root, delete=False) as tmp:
        staged = Path(tmp.name)
    try:
        staged.write_bytes((json.dumps(status, indent=2) + "\n").encode("ascii"))
        staged.replace(target)
    finally:
        staged.unlink(missing_ok=True)
    return target


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    parser.add_argument("--latest", required=True)
    parser.add_argument("--build", required=True, type=int)
    parser.add_argument("--minimum", required=True, type=int)
    parser.add_argument("--signer-sha256", required=True, help="Previously verified certificate SHA-256")
    parser.add_argument("--maintenance", action="store_true")
    parser.add_argument("--aapt2", default="aapt2")
    parser.add_argument("--apksigner", default="apksigner.bat" if os.name == "nt" else "apksigner")
    args = parser.parse_args(argv)
    try:
        print(generate(args))
    except (ValueError, OSError, subprocess.SubprocessError) as error:
        parser.error(str(error))


if __name__ == "__main__":
    main()
