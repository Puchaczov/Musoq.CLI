import hashlib
import json
import runpy
import sys
import unittest
from io import BytesIO
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch
from zipfile import ZipFile

import yaml


ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / "scripts/winget/prepare-manifests.py"
PROJECT = "https://github.com/Puchaczov/Musoq.CLI"


class ManifestTests(unittest.TestCase):
    def setUp(self):
        temporary = TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.output = Path(temporary.name)
        archive = BytesIO()
        with ZipFile(archive, "w") as package:
            package.writestr("Musoq.exe", b"fixture")
        self.asset = archive.getvalue()
        self.sha = hashlib.sha256(self.asset).hexdigest()

    def generate(self, version, **changes):
        download = f"{PROJECT}/releases/download/{version}/Musoq-win-x64.zip"
        release = {
            "tag_name": version,
            "draft": False,
            "prerelease": False,
            "assets": [{
                "name": "Musoq-win-x64.zip",
                "browser_download_url": download,
                "digest": f"sha256:{self.sha}",
            }],
            **changes,
        }

        def respond(request, timeout):
            url = getattr(request, "full_url", request)
            if url == f"https://api.github.com/repos/Puchaczov/Musoq.CLI/releases/tags/{version}":
                return BytesIO(json.dumps(release).encode())
            if url == download:
                return BytesIO(self.asset)
            self.assertTrue(url.startswith(
                "https://raw.githubusercontent.com/microsoft/winget-cli/master/schemas/JSON/manifests/v1.28.0/"
            ))
            # The subsequent workflow step validates against the full upstream schemas.
            return BytesIO(b'{"required":["ManifestVersion","ManifestType","PackageVersion"]}')

        args = [str(SCRIPT), version, "--output", str(self.output)]
        with patch.object(sys, "argv", args), patch("urllib.request.urlopen", respond):
            runpy.run_path(str(SCRIPT), run_name="__main__")

    def test_release_metadata(self):
        self.assertTrue((ROOT / "PRIVACY.md").read_text(encoding="utf-8").strip())
        for version in ("0.40.1", "0.40.5"):
            with self.subTest(version=version):
                self.generate(version)
                directory = self.output / "p/Puchaczov/Musoq" / version
                manifests = {}
                for path in directory.glob("*.yaml"):
                    raw = path.read_text(encoding="utf-8")
                    document = yaml.safe_load(raw)
                    kind = document["ManifestType"]
                    self.assertIn(f"winget-manifest.{kind}.1.28.0.schema.json", raw.splitlines()[0])
                    self.assertEqual(document["ManifestVersion"], "1.28.0")
                    self.assertEqual(document["PackageIdentifier"], "Puchaczov.Musoq")
                    self.assertEqual(document["PackageVersion"], version)
                    manifests[kind] = document
                self.assertEqual(set(manifests), {"installer", "version", "defaultLocale"})
                locale = manifests["defaultLocale"]
                self.assertEqual(locale["PrivacyUrl"], f"{PROJECT}/blob/main/PRIVACY.md")
                self.assertEqual(locale["PublisherSupportUrl"], f"{PROJECT}/issues")
                self.assertEqual(locale["ReleaseNotesUrl"], f"{PROJECT}/releases/tag/{version}")
                self.assertIn("files, logs, Git repositories, APIs", locale["ShortDescription"])
                self.assertIn("SQL query engine", locale["Description"])
                self.assertIn("join different sources", locale["Description"])
                self.assertIn("custom text and binary formats", locale["Description"])
                self.assertNotIn("database", locale["Tags"])
                expected_tags = {"files", "data-exploration", "sql", "binary-parsing", "log-analysis", "text-processing"}
                self.assertTrue(expected_tags <= set(locale["Tags"]))
                installer = manifests["installer"]
                self.assertEqual(installer["NestedInstallerType"], "portable")
                self.assertEqual(installer["Installers"][0]["InstallerSha256"], self.sha.upper())

    def test_rejects_paired_release_without_host(self):
        archive = BytesIO()
        with ZipFile(archive, "w") as package:
            package.writestr("Musoq.exe", b"fixture")
            package.writestr("musoq.pair.json", b"{}")
        self.asset = archive.getvalue()
        self.sha = hashlib.sha256(self.asset).hexdigest()
        with self.assertRaisesRegex(SystemExit, "Musoq.Host.exe"):
            self.generate("0.40.5")

    def test_rejects_invalid_releases(self):
        for overrides in ({"draft": True}, {"prerelease": True}, {"tag_name": "0.40.2"}, {"assets": []}):
            with self.subTest(overrides=overrides), self.assertRaises(SystemExit):
                self.generate("0.40.1", **overrides)
        with self.assertRaisesRegex(SystemExit, "stable release tag"):
            self.generate("0.40.1-beta.1")
        self.asset += b"changed"
        with self.assertRaisesRegex(SystemExit, "digest"):
            self.generate("0.40.1")
        self.assertFalse(list(self.output.rglob("*.yaml")))
