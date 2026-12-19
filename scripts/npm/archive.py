"""Extract the verified release ZIP and compare its files with the npm tarball."""

import hashlib
import os
from pathlib import Path, PurePosixPath
import shutil
import stat
import sys
import tarfile
import zipfile


def entries(archive, linux):
    files = {}
    seen = set()
    for entry in archive.infolist():
        path = PurePosixPath(entry.filename)
        key = path.as_posix().casefold() if not linux else path.as_posix()
        mode = entry.external_attr >> 16
        if (
            path.is_absolute()
            or path.as_posix() != entry.filename.rstrip("/")
            or ".." in path.parts
            or any("\\" in part or ":" in part for part in path.parts)
            or key in seen
            or stat.S_IFMT(mode) not in (0, stat.S_IFREG, stat.S_IFDIR)
        ):
            raise ValueError(f"Unsafe or duplicate ZIP path: {entry.filename}")
        seen.add(key)
        if not entry.is_dir():
            files[entry.filename] = (entry, (mode & 0o777) if linux else 0o644)

    host = "Musoq.Host" if linux else "Musoq.Host.exe"
    if "musoq.pair.json" in files or host in files:
        required = {"musoq.pair.json", host, "Musoq.dll", "Musoq.runtimeconfig.json", "Musoq.deps.json"}
        missing = sorted(required - files.keys())
        if missing:
            raise ValueError(f"Incomplete paired release: {', '.join(missing)}")
        if linux and files[host][1] & 0o111 != 0o111:
            raise ValueError(f"Incorrect executable permissions: {host}")

    if "appsettings.json" not in files:
        raise ValueError("Missing root appsettings.json")
    # Older releases ship their production settings as a separate root file.
    production = files.pop("appsettings.Production.json", None)
    if production is not None:
        files["appsettings.json"] = production

    for name in files:
        lower_name = name.casefold()
        if (
            name != "appsettings.json"
            and "/" not in name
            and lower_name.startswith("appsettings.")
            and lower_name.endswith(".json")
        ):
            raise ValueError(f"Unexpected root settings file: {name}")
    return files


def extract(zip_path, destination, linux):
    with zipfile.ZipFile(zip_path) as archive:
        for name, (entry, permissions) in entries(archive, linux).items():
            output = destination / name
            output.parent.mkdir(parents=True, exist_ok=True)
            with archive.open(entry) as source, output.open("xb") as target:
                shutil.copyfileobj(source, target)
            output.chmod(permissions)


def digest(stream):
    with stream:
        return hashlib.file_digest(stream, "sha256").digest()


def verify(zip_path, tar_path, linux, executable, cpu):
    with zipfile.ZipFile(zip_path) as archive, tarfile.open(tar_path, "r:gz") as tar:
        files = entries(archive, linux)
        for name in (executable, "license.txt", "third-party-notices/report.json"):
            if name not in files:
                raise ValueError(f"Missing required release file: {name}")
        if linux:
            with archive.open(executable) as source:
                header = source.read(20)
            machine = {"x64": 62, "arm64": 183}[cpu]
            if (
                header[:6] != b"\x7fELF\x02\x01"
                or int.from_bytes(header[18:20], "little") != machine
                or files[executable][1] & 0o111 != 0o111
            ):
                raise ValueError(f"Incorrect ELF architecture or permissions: {executable}")

        for member in tar:
            if member.name in ("package/package.json", "package/README.md") and member.isfile():
                continue
            if member.isdir() and (
                member.name in ("package", "package/native") or member.name.startswith("package/native/")
            ):
                continue
            if not member.isfile() or not member.name.startswith("package/native/"):
                raise ValueError(f"Unexpected tar member: {member.name}")
            name = member.name.removeprefix("package/native/")
            original = files.pop(name, None)
            if original is None:
                raise ValueError(f"Unexpected or duplicate tar file: {name}")
            entry, permissions = original
            # npm pack applies its umask. The executable bits must survive unchanged.
            if (linux and member.mode & 0o777 != permissions & ~0o022) or member.size != entry.file_size:
                raise ValueError(f"Changed permissions or size: {name}")
            if digest(tar.extractfile(member)) != digest(archive.open(entry)):
                raise ValueError(f"Changed file contents: {name}")
        if files:
            raise ValueError(f"npm omitted {len(files)} files, starting with {next(iter(files))}")


if __name__ == "__main__":
    command, zip_file, output, platform, *arguments = sys.argv[1:]
    os.umask(0o022)
    if command == "extract":
        extract(Path(zip_file), Path(output), platform == "linux")
    elif command == "verify":
        verify(Path(zip_file), Path(output), platform == "linux", *arguments)
    else:
        raise ValueError(f"Unknown archive command: {command}")
