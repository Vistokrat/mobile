import contextlib
import hashlib
import io
import json
from pathlib import Path
import runpy
import subprocess
import tempfile
import unittest
from unittest.mock import patch


ROOT = Path(__file__).resolve().parents[1]
CLI = runpy.run_path(str(ROOT / "tool/release_status.py"))["main"]
PIN = "ab" * 32


class ReleaseStatus(unittest.TestCase):
    def setUp(self):
        area = tempfile.TemporaryDirectory(dir=ROOT)
        self.addCleanup(area.cleanup)
        self.root = Path(area.name)
        self.target = self.root / "status.json"
        self.args = [str(self.root), "--latest", "0.1.16", "--build", "33",
                     "--minimum", "1", "--signer-sha256", PIN.upper()]
        self.paths = {}
        for abi in ("arm64-v8a", "x86_64"):
            apk = self.root / f"Vistokrat-0.1.16-local-33-{abi}.apk"
            apk.write_bytes(abi.encode())
            self.paths[abi] = apk
        self.replace = ("", "")
        self.tools = self.enterContext(patch("subprocess.check_output", side_effect=self.output))
        self.enterContext(contextlib.redirect_stdout(io.StringIO()))

    def output(self, command, **kwargs):
        _, operation, mode, apk = command
        abi = apk.read_text()
        code = 2033 if abi == "arm64-v8a" else 4033
        result = {
            ("verify", "--print-certs"): f"Signer #1 certificate SHA-256 digest: {PIN}\n",
            ("dump", "badging"): (
                f"package: name='com.preferans.preferans' versionCode='{code}' "
                f"versionName='0.1.16-local' compileSdkVersion='36'\n"
                f"minSdkVersion:'24'\nnative-code: '{abi}'\n"),
            ("dump", "resources"): (
                '    resource 0x7f0c000b string/vistokrat_build_number\n      () "33"\n'
                '    resource 0x7f0c000c string/vistokrat_update_channel\n      () "public"\n'),
        }[operation, mode]
        return result.replace(*self.replace) if abi == "x86_64" else result

    def reject(self, reason, *extra):
        self.target.write_bytes(b"old")
        with contextlib.redirect_stderr(io.StringIO()) as stderr, self.assertRaises(SystemExit) as exc:
            CLI([*self.args, *extra])
        self.assertEqual(exc.exception.code, 2)
        self.assertIn(reason, stderr.getvalue())
        self.assertEqual(self.target.read_bytes(), b"old")

    def test_exact_status(self):
        for maintenance in (False, True):
            CLI(self.args + (["--maintenance"] if maintenance else []))
            self.assertEqual(json.loads(self.target.read_bytes()), {
                "schema": 1, "latest": "0.1.16", "build": 33, "minimum": 1,
                "maintenance": maintenance,
                "apks": {abi: {"bytes": len(abi), "sha256": hashlib.sha256(abi.encode()).hexdigest(),
                               "versionCode": code} for abi, code in (("arm64-v8a", 2033), ("x86_64", 4033))}
            })

    def test_bad_second_apk_keeps_old_status(self):
        for old, new, reason in [
                ("com.preferans.preferans", "com.other", "package"),
                ("0.1.16-local", "0.1.15-local", "version"),
                ("4033", "0", "version"), ("4033", "2147483648", "version"),
                ("'24'", "'25'", "minSdk"), ("x86_64", "arm64-v8a", "ABI"),
                ('"33"', '"32"', "build_number"), ("public", "lab", "update_channel"),
                (PIN, "cc" * 32, "signer"),
                (PIN, PIN + "\nSigner #2 certificate SHA-256 digest: " + PIN, "signer")]:
            with self.subTest(old=old, new=new):
                self.replace = old, new
                self.reject(reason)

    def test_invalid_args_and_path(self):
        self.reject("major.minor.patch", "--latest", "../0.1.16")
        self.reject("minimum", "--minimum", "34")
        self.reject("minimum", "--minimum", "0")
        self.reject("fingerprint", "--signer-sha256", "abcd")
        self.paths["arm64-v8a"].rename(self.root / "wrong.apk")
        self.reject("filenames")
        self.tools.assert_not_called()

    def test_size_limits(self):
        for size in (0, 134217729):
            with self.paths["arm64-v8a"].open("wb") as stream:
                stream.truncate(size)
            self.reject("size")
        self.tools.assert_not_called()

    def test_verifier_error(self):
        self.tools.side_effect = subprocess.CalledProcessError(1, ["apksigner"])
        self.reject("apksigner")


if __name__ == "__main__":
    unittest.main()
