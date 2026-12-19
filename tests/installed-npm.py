"""Pack a trusted local x64 candidate and exercise the real npm shim offline."""
import json
import os
from pathlib import Path
import shutil
import sys
import tempfile
from zipfile import ZipFile

scripts = Path(__file__).resolve().parents[1] / "scripts" / "npm"
sys.path.insert(0, str(scripts))
from archive import extract, verify
from smoke_runtime import assert_server, assert_version, command


def test_package(candidate, work):
    with ZipFile(candidate) as release:
        pair = json.loads(release.read("musoq.pair.json"))
    version = pair["version"]
    platform = {"win-x64": "win32-x64", "linux-x64": "linux-x64", "linux-musl-x64": "linux-x64-musl"}[pair["rid"]]
    name = "@musoq/" + platform
    windows = os.name == "nt"
    binary = "Musoq.exe" if windows else "Musoq"
    npm = [shutil.which("npm.cmd" if windows else "npm"), "--offline", "--ignore-scripts",
           "--no-audit", "--no-fund", "--cache", str(work / "cache")]

    def pack(directory, metadata):
        metadata["version"] = version
        (directory / "package.json").write_text(json.dumps(metadata), encoding="utf-8")
        result = command([*npm, "pack", "--json", "--pack-destination", str(work), str(directory)])
        return work / json.loads(result.stdout)[0]["filename"]

    package = work / "platform"
    extract(candidate, package / "native", not windows)
    native_tar = pack(package, {"name": name, "files": ["native/"]})
    verify(candidate, native_tar, not windows, binary, "x64")
    launcher = work / "launcher"
    launcher.mkdir()
    for filename in ("musoq.mjs", "platforms.mjs"):
        shutil.copyfile(scripts / filename, launcher / filename)
    (launcher / "musoq.mjs").chmod(0o755)
    shim_tar = pack(launcher, {
        "name": "musoq", "bin": {"musoq": "musoq.mjs"}, "optionalDependencies": {name: version}
    })

    command([*npm, "install", "--prefix", str(work), str(native_tar), str(shim_tar)])
    modules = work / "node_modules"
    shim = [str(modules / ".bin" / "musoq")]
    if windows:
        shim = [os.environ["ComSpec"], "/d", "/c", shim[0] + ".cmd"]
    assert_version(command([*shim, "--version"]), version)
    native = modules / name / "native" / binary
    assert_server([shutil.which("node"), str(modules / "musoq" / "musoq.mjs")], shim, native, work, version)
    command([*npm, "uninstall", "--prefix", str(work), "musoq", name])
    if native.exists() or (modules / "musoq").exists():
        raise RuntimeError("npm uninstall left the CLI installed")
    print(f"PASS installed npm lifecycle for {platform}")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as scratch:
        test_package(Path(sys.argv[1]).resolve(), Path(scratch))
