"""Probe only the installation created by an installer acceptance script."""
import json
import os
from pathlib import Path
import subprocess
import sys
from urllib.request import urlopen


def exercise(directory, version, leave_running):
    executable = directory / ("Musoq.exe" if os.name == "nt" else "Musoq")
    manifest = directory / "musoq.bootstrap.json"
    manifest.write_text(json.dumps({
        "schemaVersion": 1, "stateRoot": "state", "transport": {"httpPort": "ephemeral"}
    }), encoding="utf-8")

    def command(*args):
        result = subprocess.run(
            [executable, *args], cwd=directory, stdin=subprocess.DEVNULL,
            capture_output=True, timeout=90, encoding="utf-8", errors="replace"
        )
        if result.returncode:
            raise RuntimeError(f"{args} exited {result.returncode}: {result.stderr} {result.stdout}")
        return result.stdout

    def ready():
        descriptor, = (directory / ".musoq-runtime").glob("*/runtime.json")
        info = json.loads(descriptor.read_text(encoding="utf-8-sig"))
        if info["state"] != "Ready" or info["version"] != version:
            raise RuntimeError("Unexpected server identity or state")
        endpoint = f"http://127.0.0.1:{info['effectiveHttpPort']}"
        with urlopen(endpoint + "/application/is-ready", timeout=5) as response:
            if response.headers["X-Musoq-Instance-Identity"] != info["instanceIdentity"]:
                raise RuntimeError("Readiness came from another installation")
        return info["processId"]

    def query():
        rows = command("run", "SELECT 37 AS Value FROM system.dual()", "--hint", "sql", "--format", "json")
        if json.loads(rows) != [{"Value": 37}]:
            raise RuntimeError(rows)

    if command("--version").splitlines()[0].lower() != f"musoq {version}":
        raise RuntimeError("Wrong CLI version")
    command("--help")
    command("skills", "--help")
    try:
        query()
        pid = ready()
        query()
        if ready() != pid:
            raise RuntimeError("Warm query changed servers")
        command("quit", "--wait", "20")
        command("serve", "--python-support", "disabled")
        print(f"Installed {version}, explicit server PID {ready()}", flush=True)
        if leave_running:
            return
    except BaseException:
        command("quit", "--wait", "20")
        raise
    command("quit", "--wait", "20")


if __name__ == "__main__":
    exercise(Path(sys.argv[1]).resolve(), sys.argv[2], sys.argv[3] == "running")
