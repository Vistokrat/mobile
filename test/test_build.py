import base64
import json
import os
import runpy
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch
from zipfile import ZipFile


class AndroidSupport(unittest.TestCase):
    def test_badging_requires_one_unambiguous_minimum(self):
        tools = Path(__file__).resolve().parents[1] / "tool"
        with patch.object(sys, "path", [str(tools), *sys.path]):
            native = runpy.run_path(str(tools / "check_native.py"))
        with tempfile.TemporaryDirectory() as work:
            sdk = Path(work) / "Android SDK"
            aapt = sdk / "build-tools/36.0.0" / ("aapt2.exe" if os.name == "nt" else "aapt2")
            aapt.parent.mkdir(parents=True)
            aapt.touch()
            apk = Path(work) / "split file.apk"
            with patch.dict(os.environ, {"ANDROID_HOME": str(sdk)}, clear=True), \
                    patch("subprocess.check_output") as run:
                check = native["check_android_floor"]
                for badging in ["minSdkVersion:'24'", "sdkVersion:'24'"]:
                    run.return_value = badging + "\ntargetSdkVersion:'36'\n"
                    check(apk)
                    self.assertEqual(run.call_args.args[0], [aapt, "dump", "badging", apk])
                for badging in ["targetSdkVersion:'24'", "minSdkVersion:'23'",
                                "sdkVersion:'25'", "minSdkVersion:'24'\nsdkVersion:'28'",
                                "minSdkVersion:'24beta'", "minSdkVersion:'24' unexpected"]:
                    with self.subTest(badging=badging):
                        run.return_value = badging
                        with self.assertRaisesRegex(SystemExit, "minSdk"):
                            check(apk)
                run.side_effect = subprocess.CalledProcessError(1, ["aapt2"])
                with self.assertRaises(subprocess.CalledProcessError):
                    check(apk)
                aapt.unlink()
                with self.assertRaisesRegex(SystemExit, "aapt2"):
                    check(apk)


class BuildContract(unittest.TestCase):
    def setUp(self):
        area = tempfile.TemporaryDirectory()
        self.addCleanup(area.cleanup)
        self.root = Path(area.name).resolve()
        self.mobile = self.root / "client checkout"
        sdk = self.root / "Android SDK"
        executable = "aapt2.exe" if os.name == "nt" else "aapt2"
        aapt = sdk / "build-tools/36.0.0" / executable
        aapt.parent.mkdir(parents=True)
        aapt.touch()
        self.enterContext(patch.dict(os.environ, {"ANDROID_HOME": str(sdk)}))
        self.badging = self.enterContext(patch("subprocess.check_output", return_value="sdkVersion:'24'\n"))
        (self.mobile / "tool").mkdir(parents=True)
        self.script = self.mobile / "tool/build_local.py"
        shutil.copyfile(Path(__file__).resolve().parents[1] / "tool/build_local.py", self.script)
        (self.mobile / "pubspec.yaml").write_text("version: 1.2.3+45\ndependencies:\n  flutter_rust_bridge: 2.13.0\n")
        (self.mobile / "engine.rev").write_text("v2.0.1\n")
        (self.root / "engine").mkdir()
        (self.root / "engine/Cargo.toml").write_text(
            '[package]\nname = "preferans_engine"\nversion = "2.0.1"\n'
            '[dependencies]\nflutter_rust_bridge = "=2.13.0"\n')
        (self.root / "engine/src").mkdir()
        (self.root / "engine/src/frb_generated.rs").write_text(
            'const FLUTTER_RUST_BRIDGE_CODEGEN_VERSION: &str = "2.13.0";\n'
            'const FLUTTER_RUST_BRIDGE_CODEGEN_CONTENT_HASH: i32 = 125;')
        (self.mobile / "lib/bridge").mkdir(parents=True)
        (self.mobile / "lib/bridge/frb_generated.dart").write_text(
            "String get codegenVersion => '2.13.0';\nint get rustContentHash => 125;")

    def test_incompatible_bindings_refused(self):
        file = self.root / "engine/src/frb_generated.rs"
        original = file.read_text()
        for value in (original.replace("125", "124"), original.replace("2.13.0", "2.12.0")):
            file.write_text(value)
            self.assertIn("Incompatible Flutter Rust Bridge", self.evaluate().stderr)

    def evaluate(self, *args):
        return subprocess.run([sys.executable, "-B", self.script, "--check-only", *args],
                              cwd=self.root, text=True, capture_output=True, timeout=15)

    def fake_local_apks(self, args, **kwargs):
        if "apk" not in args:
            return
        out = self.mobile / "build/app/outputs/flutter-apk"
        out.mkdir(parents=True, exist_ok=True)
        for abi, filename in (("x86_64", "app-x86_64-local-release.apk"),
                              ("arm64-v8a", "app-local-arm64-v8a-release.apk")):
            with ZipFile(out / filename, "w") as archive:
                archive.writestr("AndroidManifest.xml", abi)

    def test_mobile_release_is_independent(self):
        result = self.evaluate("--tag", "v1.2.3+45")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("Android 1.2.3+45", result.stdout)
        self.assertIn("Mobile tag does not match", self.evaluate("--tag", "v1.2.3+44").stderr)

    def test_override_requires_an_untagged_local_build(self):
        for extra in ([], ["--tag", "v1.2.3+45"], ["--tag", "v1.2.3+45", "--local-test"]):
            with self.subTest(extra=extra), patch.object(sys, "argv",
                    [str(self.script), "--check-only", "--build-number", "46", *extra]):
                with self.assertRaises(SystemExit) as failure:
                    runpy.run_path(str(self.script), run_name="__main__")
                self.assertEqual(failure.exception.code, 2)
        with patch.object(sys, "argv", [str(self.script), "--local-test",
                "--check-only", "--build-number", "46"]):
            runpy.run_path(str(self.script), run_name="__main__")

    def test_ndk_writes_to_the_actual_flutter_checkout(self):
        with (
            patch.object(sys, "argv", [str(self.script), "--local-test"]),
            patch("shutil.which", return_value="flutter"),
            patch("subprocess.run", side_effect=self.fake_local_apks) as run,
        ):
            runpy.run_path(str(self.script), run_name="__main__")
        (ndk,) = (call for call in run.call_args_list if call.args[0][:2] == ["cargo", "ndk"])
        self.assertEqual(ndk.kwargs["cwd"], self.root / "engine")
        args = ndk.args[0]
        output = ndk.kwargs["cwd"] / args[args.index("-o") + 1]
        self.assertEqual(output.resolve(), self.mobile / "android/app/src/release/jniLibs")
        apk = run.call_args_list[-1]
        self.assertIn("--build-name=1.2.3-local", apk.args[0])
        self.assertEqual(apk.args[0][apk.args[0].index("--flavor") + 1], "local")
        self.assertEqual(apk.kwargs["env"]["PREF_ANDROID_TEST_APK"], "1")
        self.assertNotIn("PREF_LOCAL_ONLINE", apk.kwargs["env"])
        self.assertEqual(self.badging.call_count, 2)
        for abi in ("arm64-v8a", "x86_64"):
            path = self.mobile / f"build/local-apks/app-local-{abi}-release.apk"
            with ZipFile(path) as archive:
                self.assertEqual(archive.read("AndroidManifest.xml").decode(), abi)

    def test_stale_local_outputs_are_never_forwarded(self):
        self.fake_local_apks(["apk"])
        with (patch.object(sys, "argv", [str(self.script), "--local-test"]),
              patch("shutil.which", return_value="flutter"), patch("subprocess.run")):
            with self.assertRaisesRegex(SystemExit, "fresh local APK"):
                runpy.run_path(str(self.script), run_name="__main__")
        self.assertFalse((self.mobile / "build/local-apks").exists())

    def test_release_refuses_ambient_test_flags_before_any_subprocess(self):
        with (patch.object(sys, "argv", [str(self.script)]),
              patch.dict(os.environ, {"PREF_ANDROID_TEST_APK": "1", "PREF_LOCAL_ONLINE": "1"},
                         clear=True), patch("subprocess.run") as run):
            with self.assertRaisesRegex(SystemExit, "Release signing requires"):
                runpy.run_path(str(self.script), run_name="__main__")
            run.assert_not_called()
        self.assertFalse((self.mobile / "build").exists())

    def public_fixture(self):
        path = self.root / "public.json"
        ca = b"-----BEGIN CERTIFICATE-----\nZml4dHVyZQ==\n-----END CERTIFICATE-----"
        path.write_text(json.dumps({"PREF_ONLINE_ROOT": base64.b64encode(ca).decode()}))
        return path

    def test_android_floor_before_local_handoff(self):
        for args in (["--local-test"], ["--config", str(self.public_fixture())]):
            with (self.subTest(args=args), patch.object(sys, "argv", [str(self.script), *args]),
                  patch("shutil.which", return_value="flutter"),
                  patch("subprocess.run", side_effect=self.fake_local_apks)):
                self.badging.side_effect = ["sdkVersion:'24'\n", "sdkVersion:'29'\n"]
                with self.assertRaisesRegex(SystemExit, "minSdk"):
                    runpy.run_path(str(self.script), run_name="__main__")
                self.assertFalse((self.mobile / "build/local-apks").exists())

    def test_explicit_config_uses_local_flavor_and_strips_release_inputs(self):
        path = self.public_fixture()
        with (patch.object(sys, "argv", [str(self.script), "--config", str(path)]),
              patch.dict(os.environ, {"VISTOKRAT_RELEASE_KEY_ALIAS": "release-fixture"}),
              patch("shutil.which", return_value="flutter"),
              patch("subprocess.run", side_effect=self.fake_local_apks) as run):
            runpy.run_path(str(self.script), run_name="__main__")
        for call in run.call_args_list:
            self.assertNotIn("VISTOKRAT_RELEASE_KEY_ALIAS", call.kwargs["env"])
        apk = run.call_args_list[-1]
        self.assertEqual(apk.kwargs["env"]["PREF_LOCAL_ONLINE"], "1")
        self.assertEqual(apk.kwargs["env"]["PREF_ANDROID_TEST_APK"], "1")
        self.assertIn("--build-name=1.2.3-local", apk.args[0])
        self.assertIn("--dart-define-from-file=" + str(path), apk.args[0])
        self.assertNotEqual(self.evaluate("--config", str(path), "--tag", "v1.2.3+45").returncode, 0)

    def test_release_handoff_verifies_inputs_and_only_forwards_to_final_build(self):
        source = self.root / "fixture"
        source.write_bytes(b"fixture only, never signed")
        inputs = {"VISTOKRAT_RELEASE_" + key: value for key, value in {
            "STORE_FILE": str(source), "STORE_PASSWORD": "fixture", "KEY_ALIAS": "fixture",
            "KEY_PASSWORD": "fixture", "CERT_SHA256": "a" * 64}.items()}
        def fake_build(args, **kwargs):
            if "verify" in args:
                return subprocess.CompletedProcess(args, 0,
                    stdout="Signer #1 certificate SHA-256 digest: " + digest)
            if "apk" in args:
                out = self.mobile / "build/app/outputs/flutter-apk"
                out.mkdir(parents=True, exist_ok=True)
                for abi in ("x86_64", "arm64-v8a"):
                    with ZipFile(out / f"app-{abi}-release.apk", "w") as archive:
                        archive.writestr("AndroidManifest.xml", abi)
        digest = "a" * 64
        with (patch.object(sys, "argv", [str(self.script)]), patch.dict(os.environ, inputs),
              patch("shutil.which", side_effect=lambda name: name),
              patch("subprocess.run", side_effect=fake_build) as run):
            runpy.run_path(str(self.script), run_name="__main__")
            (apk,) = (call for call in run.call_args_list if "apk" in call.args[0])
            self.assertEqual(len([c for c in run.call_args_list if "verify" in c.args[0]]), 2)
            for call in run.call_args_list:
                if "apk" in call.args[0]:
                    continue
                self.assertTrue(inputs.keys().isdisjoint(call.kwargs["env"]))
            self.assertNotIn("--flavor", apk.args[0])
            self.assertTrue(inputs.items() <= apk.kwargs["env"].items())
            self.assertEqual(self.badging.call_count, 2)
            for call in self.badging.call_args_list:
                self.assertTrue(inputs.keys().isdisjoint(call.kwargs["env"]))
            self.badging.side_effect = ["minSdkVersion:'24'\n", "minSdkVersion:'29'\n"]
            with self.assertRaisesRegex(SystemExit, "minSdk"):
                runpy.run_path(str(self.script), run_name="__main__")
            self.badging.side_effect = None
            digest = "f" * 64
            with self.assertRaisesRegex(SystemExit, "Unexpected signing certificate"):
                runpy.run_path(str(self.script), run_name="__main__")
            run.side_effect = None
            with self.assertRaisesRegex(SystemExit, "fresh release APK"):
                runpy.run_path(str(self.script), run_name="__main__")
            run.reset_mock()
            os.environ["VISTOKRAT_RELEASE_KEY_ALIAS"] = "AndroidDebugKey"
            with self.assertRaisesRegex(SystemExit, "non-debug"):
                runpy.run_path(str(self.script), run_name="__main__")
            run.assert_not_called()

    def test_incompatible_checkout_refused(self):
        (self.mobile / "engine.rev").write_text("v2.1.0")
        result = self.evaluate()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Incompatible engine", result.stderr)
        self.assertFalse((self.mobile / "build").exists())

    def test_missing_engine_stops_before_flutter(self):
        (self.root / "engine").rename(self.root / "other-engine")
        result = self.evaluate()
        with self.assertRaises(subprocess.CalledProcessError):
            result.check_returncode()
        self.assertIn("Missing ../engine/Cargo.toml", result.stderr)
        self.assertFalse((self.mobile / "build").exists())

    def test_unknown_defines_refused(self):
        path = self.root / "other.json"
        path.write_text('{"unknown": true}')
        result = self.evaluate("--config", str(path))
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("expected a single public CA", result.stderr)
