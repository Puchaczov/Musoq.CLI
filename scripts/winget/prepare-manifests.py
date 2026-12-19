import argparse
import hashlib
import json
import os
import re
import shutil
from pathlib import Path
from tempfile import TemporaryDirectory
from urllib.request import Request, urlopen
from zipfile import ZipFile

import yaml
from jsonschema import validate


def main():
    parser = argparse.ArgumentParser(description="Prepare WinGet manifests for a published Musoq CLI release.")
    parser.add_argument("version", help="Exact published stable release tag")
    parser.add_argument("--output", type=Path, default=Path("manifests"), help="Manifest output root")
    args = parser.parse_args()

    repository = "Puchaczov/Musoq.CLI"
    package_id = "Puchaczov.Musoq"
    version = args.version
    if not re.fullmatch(r"(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)", version):
        raise SystemExit(f"Expected a stable release tag such as 0.40.1, got {version!r}")

    project_url = f"https://github.com/{repository}"
    asset_name = "Musoq-win-x64.zip"
    asset_url = f"{project_url}/releases/download/{version}/{asset_name}"
    release_request = Request(f"https://api.github.com/repos/{repository}/releases/tags/{version}")
    if token := os.environ.get("RELEASE_READ_TOKEN"):
        release_request.add_header("Authorization", f"Bearer {token}")
    with urlopen(release_request, timeout=60) as response:
        release = json.load(response)
    if release["tag_name"] != version or release["draft"] or release["prerelease"]:
        raise SystemExit("Expected the exact published stable GitHub Release")
    assets = [asset for asset in release["assets"] if asset["name"] == asset_name]
    if len(assets) != 1 or assets[0]["browser_download_url"] != asset_url:
        raise SystemExit(f"Release {version} must contain the public asset {asset_name}")

    with TemporaryDirectory() as temporary:
        zip_path = Path(temporary) / asset_name
        with urlopen(asset_url, timeout=120) as response, zip_path.open("wb") as output:
            shutil.copyfileobj(response, output)
        with zip_path.open("rb") as stream:
            digest = hashlib.file_digest(stream, "sha256").hexdigest()
        if assets[0].get("digest") != f"sha256:{digest}":
            raise SystemExit("The downloaded ZIP does not match the GitHub Release asset digest")
        with ZipFile(zip_path) as archive:
            names = set(archive.namelist())
            if "Musoq.exe" not in names:
                raise SystemExit("Expected Musoq.exe at the root of the release ZIP")
            if "musoq.pair.json" in names or "Musoq.Host.exe" in names:
                required = {"musoq.pair.json", "Musoq.Host.exe", "Musoq.dll",
                            "Musoq.runtimeconfig.json", "Musoq.deps.json"}
                missing = sorted(required - names)
                if missing:
                    raise SystemExit(f"Incomplete paired release: {', '.join(missing)}")

    schema_version = "1.28.0"
    base = {
        "PackageIdentifier": package_id,
        "PackageVersion": version,
        "ManifestVersion": schema_version,
    }
    manifests = {
        "version": {"DefaultLocale": "en-US"},
        "defaultLocale": {
            "PackageLocale": "en-US",
            "Publisher": "Puchaczov",
            "PublisherUrl": "https://github.com/Puchaczov",
            "PublisherSupportUrl": f"{project_url}/issues",
            "PackageName": "Musoq",
            "PackageUrl": project_url,
            "PrivacyUrl": f"{project_url}/blob/main/PRIVACY.md",
            "License": "MIT",
            "LicenseUrl": f"{project_url}/blob/main/LICENSE",
            "ShortDescription": "Query files, logs, Git repositories, APIs and system resources using SQL.",
            "Description": (
                "Musoq is a SQL query engine for files, logs, Git repositories, APIs and "
                "operating system resources. Query data directly where it lives and join "
                "different sources without importing them into a database first. "
                "Describe custom text and binary formats directly in SQL and query their "
                "contents using automatically generated parsers. Extend Musoq with "
                "additional data source plugins and custom functions."
            ),
            "Moniker": "musoq",
            "Tags": [
                "binary-parsing",
                "cli",
                "command-line",
                "data-analysis",
                "data-exploration",
                "data-processing",
                "developer-tools",
                "files",
                "log-analysis",
                "query",
                "sql",
                "text-processing",
            ],
            "ReleaseNotesUrl": f"{project_url}/releases/tag/{version}",
        },
        "installer": {
            "InstallerType": "zip",
            "NestedInstallerType": "portable",
            "NestedInstallerFiles": [{"RelativeFilePath": "Musoq.exe"}],
            "ArchiveBinariesDependOnPath": True,
            "Commands": ["musoq"],
            "Installers": [{
                "Architecture": "x64",
                "InstallerUrl": asset_url,
                "InstallerSha256": digest.upper(),
            }],
        },
    }
    directory = args.output / "p/Puchaczov/Musoq" / version
    directory.mkdir(parents=True, exist_ok=True)
    suffix = {"version": "", "defaultLocale": ".locale.en-US", "installer": ".installer"}
    for kind, fields in manifests.items():
        schema_url = f"https://aka.ms/winget-manifest.{kind}.{schema_version}.schema.json"
        schema_path = f"schemas/JSON/manifests/v{schema_version}/manifest.{kind}.{schema_version}.json"
        with urlopen(f"https://raw.githubusercontent.com/microsoft/winget-cli/master/{schema_path}", timeout=60) as response:
            schema = json.load(response)
        document = {**base, "ManifestType": kind, **fields}
        validate(document, schema)
        path = directory / f"{package_id}{suffix[kind]}.yaml"
        path.write_text(
            f"# yaml-language-server: $schema={schema_url}\n\n"
            + yaml.safe_dump(document, sort_keys=False),
            encoding="utf-8",
        )
        print(path)
    print(f"Verified {asset_name} SHA-256 {digest}")


if __name__ == "__main__":
    main()
