"""Exercise Mac release gates with a tiny app bundle, without Xcode or codesign."""
import importlib.util
import plistlib
import tempfile
import unittest
from pathlib import Path

VERIFIER = Path(__file__).resolve().parents[1] / "verify-macos-app.py"
spec = importlib.util.spec_from_file_location("verify_macos_app", VERIFIER)
verifier = importlib.util.module_from_spec(spec)
spec.loader.exec_module(verifier)

SIGNED = """CodeDirectory v=20500 size=1 flags=0x10000(runtime) hashes=1+7 location=embedded
Authority=Developer ID Application: Example (TEAM)
Timestamp=1 Jan 2026 at 00:00:00
"""
SANDBOX = {"com.apple.security.app-sandbox": True}


class MacAppVerificationTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory(prefix="pagehum-mac-test-")
        self.addCleanup(temporary.cleanup)
        self.app = Path(temporary.name) / "Pagehum.app"
        self.contents = self.app / "Contents"
        for directory in ("MacOS", "Resources", "Frameworks/KokoroSwift.framework",
                          "Frameworks/MLX.framework", "Frameworks/Cmlx.framework"):
            (self.contents / directory).mkdir(parents=True)
        self.info = {
            "CFBundleSupportedPlatforms": ["MacOSX"],
            "CFBundleIdentifier": "com.mieraidihaimu.pagehum",
            "CFBundleShortVersionString": "1.0",
            "CFBundleExecutable": "Pagehum",
            "LSMinimumSystemVersion": "15.6",
        }
        self.write_info()
        (self.contents / "Resources/PrivacyInfo.xcprivacy").write_bytes(
            plistlib.dumps({"NSPrivacyTracking": False}))
        (self.contents / "MacOS/Pagehum").touch()

    def write_info(self, **changes):
        (self.contents / "Info.plist").write_bytes(plistlib.dumps({**self.info, **changes}))

    def assert_rejected(self, message, version=None):
        with self.assertRaisesRegex(ValueError, message):
            verifier.verify_bundle(self.app, version)

    def test_accepts_complete_app(self):
        verifier.verify_bundle(self.app, "1.0")

    def test_rejects_wrong_metadata(self):
        for changes, message in (
            ({"CFBundleSupportedPlatforms": ["iPhoneOS"]}, "macOS"),
            ({"CFBundleIdentifier": "com.testing.mier.pagehum"}, "bundle identifier"),
            ({"LSMinimumSystemVersion": "26.0"}, "Minimum macOS"),
        ):
            with self.subTest(changes=changes):
                self.write_info(**changes)
                self.assert_rejected(message)

    def test_rejects_version_mismatch(self):
        self.assert_rejected("does not match", "1.1")

    def test_rejects_missing_framework(self):
        (self.contents / "Frameworks/MLX.framework").rmdir()
        self.assert_rejected("MLX.framework")

    def test_rejects_bundled_weights_and_share_extension(self):
        weights = self.contents / "Resources/voices.npz"
        weights.touch()
        self.assert_rejected("voices.npz")
        weights.unlink()
        (self.contents / "PlugIns/PagehumShare.appex").mkdir(parents=True)
        self.assert_rejected("share extension")

    def test_accepts_distribution_signature(self):
        verifier.verify_signature(SIGNED, SANDBOX)

    def test_rejects_weak_signatures(self):
        for details, entitlements, message in (
            (SIGNED.replace("Developer ID Application", "Apple Development"), SANDBOX, "Developer ID"),
            (SIGNED.replace("(runtime)", "(none)"), SANDBOX, "Hardened runtime"),
            (SIGNED.replace("Timestamp=", "Signed Time="), SANDBOX, "timestamp"),
            (SIGNED, {}, "sandbox"),
            *((SIGNED, {**SANDBOX, key: True}, key) for key in verifier.FORBIDDEN_ENTITLEMENTS),
        ):
            with self.subTest(message=message), self.assertRaisesRegex(ValueError, message):
                verifier.verify_signature(details, entitlements)


if __name__ == "__main__":
    unittest.main()
