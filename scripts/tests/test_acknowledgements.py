import json
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]
RESOLVED = ROOT / "Pagehum.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved"
CLI_ONLY = {"swift-argument-parser"}


class AcknowledgementsTests(unittest.TestCase):
    def test_every_app_package_has_a_license(self):
        items = json.loads((ROOT / "Pagehum/Acknowledgements.json").read_text(encoding="utf-8"))
        licensed = {item["name"].lower() for item in items if item["license"].strip()}
        packages = {pin["identity"] for pin in json.loads(RESOLVED.read_text())["pins"]}
        self.assertEqual(packages - CLI_ONLY - licensed, set())


if __name__ == "__main__":
    unittest.main()
