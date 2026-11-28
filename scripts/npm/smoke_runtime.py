"""Exercise npm's real shims and installed CLI using test-owned state and a loopback server."""

import ctypes
import json
import os
from pathlib import Path
import re
import shutil
import signal
import socket
import subprocess
import sys
import time
from urllib.error import URLError
from urllib.request import urlopen


def command(args, env=None, check=True):
    result = subprocess.run(args, env=env, capture_output=True, encoding="utf-8", timeout=180)
    if check and result.returncode != 0:
        raise RuntimeError(f"{args} exited {result.returncode}\n{result.stdout}\n{result.stderr}")
    return result


def assert_version(result, version):
    if not re.search(rf"(?<![\w.-]){re.escape(version)}(?![\w.-])", result.stdout):
        raise ValueError(f"Expected version {version}, got {result.stdout!r}")


def owned_port():
    with socket.socket() as listener:
        listener.bind(("127.0.0.1", 0))
        return listener.getsockname()[1]


def host_settings(home, temp, endpoint):
    return [
        f"--host:Musoq:HomeDirectory={home}",
        f"--host:EnvironmentVariables:MusoqHomeDirectory={home}",
        f"--host:Musoq:CommandLineModulesDirectory={home / 'Modules'}",
        f"--host:UserSettingsPath={home / 'settings.json'}",
        f"--host:DataSourcesDirectory={home / 'DataSources'}",
        f"--host:CacheDirectoryPath={home / 'Cache'}",
        f"--host:LogsDirectory={home / 'Logs'}",
        f"--host:ShadowCopyTargetDirectory={home / 'Shadow'}",
        f"--host:TemporaryDirectory={temp}",
        f"--host:Musoq:Server:BaseAddress={endpoint}",
        f"--host:Kestrel:Endpoints:Http:Url={endpoint}",
    ]


def wait_ready(server, endpoint):
    deadline = time.monotonic() + 60
    while time.monotonic() < deadline and server.poll() is None:
        try:
            with urlopen(f"{endpoint}/application/is-ready", timeout=1) as response:
                if response.status == 200:
                    return
        except (OSError, URLError):
            pass
        time.sleep(0.25)
    raise RuntimeError(f"Test server did not become ready (exit code {server.poll()})")


def interrupt_windows(pid):
    console = ctypes.WinDLL("kernel32", use_last_error=True)
    console.FreeConsole()
    if not console.AttachConsole(pid):
        raise ctypes.WinError(ctypes.get_last_error())
    try:
        if not console.SetConsoleCtrlHandler(None, True) or not console.GenerateConsoleCtrlEvent(0, 0):
            raise ctypes.WinError(ctypes.get_last_error())
        time.sleep(0.25)
    finally:
        console.FreeConsole()


def run_windows_console(args):
    # CI launchers may pass down Windows' inheritable Ctrl+C-ignore flag.
    signal.signal(signal.SIGINT, lambda *_: None)
    console = ctypes.WinDLL("kernel32", use_last_error=True)
    if not console.SetConsoleCtrlHandler(None, False):
        raise ctypes.WinError(ctypes.get_last_error())
    return subprocess.call(args)


def assert_server(launcher, shim, native, scratch, version):
    port = owned_port()
    endpoint = f"http://127.0.0.1:{port}"
    home = scratch / "musoq state"
    temp = home / "Temp"
    temp.mkdir(parents=True)
    settings = host_settings(home, temp, endpoint)
    env = {
        **os.environ,
        "TEMP": str(temp),
        "TMP": str(temp),
        "TMPDIR": str(temp),
        "MUSOQ_PORT": str(port),
        "MUSOQ_SINGLE_INSTANCE_LOCK_PATH": str(home / "server.lock"),
        "DOTNET_NOLOGO": "1",
        "DOTNET_ENVIRONMENT": "Production",
        "ASPNETCORE_ENVIRONMENT": "Production",
    }
    (temp / "musoq.conf").write_text(json.dumps({"HttpPort": port}), encoding="utf-8")
    foreground = [
        *launcher, "serve", "--wait-until-exit", "--is-independent-process",
        "--bind", "127.0.0.1", "--port", str(port), *settings,
    ]
    if os.name == "nt":
        foreground = [sys.executable, __file__, "--console", *foreground]
        startup = subprocess.STARTUPINFO()
        startup.dwFlags |= subprocess.STARTF_USESHOWWINDOW
        startup.wShowWindow = subprocess.SW_HIDE
        options = {"creationflags": subprocess.CREATE_NEW_CONSOLE, "startupinfo": startup}
    else:
        options = {"start_new_session": True}

    log = home / "server.log"
    with log.open("wb") as stream:
        server = subprocess.Popen(foreground, env=env, stdout=stream, stderr=stream, **options)
        try:
            wait_ready(server, endpoint)
            with urlopen(f"{endpoint}/application/server-version", timeout=5) as response:
                reported_version = response.read().decode("utf-8").strip().strip('"')
                if reported_version != version:
                    raise ValueError(f"Expected server version {version}, got {reported_version}")
            query = "SELECT 1 AS Value FROM system.dual()"
            result = command([*shim, "run", query, "--hint", "sql", "--format", "json", *settings], env)
            if json.loads(result.stdout) != [{"Value": 1}]:
                raise ValueError(f"Unexpected query output: {result.stdout}")
            failure = ["run", "SELECT FROM", "--hint", "sql", "--format", "json", *settings]
            direct = command([str(native), *failure], env, check=False)
            wrapped = command([*shim, *failure], env, check=False)
            if direct.returncode == 0 or direct.returncode != wrapped.returncode:
                raise ValueError(f"Expected native failure status {direct.returncode}, got {wrapped.returncode}")

            if os.name == "nt":
                command([sys.executable, __file__, "--interrupt", str(server.pid)], env)
            else:
                os.killpg(server.pid, signal.SIGINT)
            if server.wait(timeout=30) != 0:
                raise ValueError(f"Foreground server did not exit cleanly on Ctrl+C: {server.returncode}")
            with socket.socket() as connection:
                connection.settimeout(3)
                if connection.connect_ex(("127.0.0.1", port)) == 0:
                    raise ValueError("Test server was still listening after Ctrl+C.")
        except Exception:
            print(log.read_text(encoding="utf-8", errors="replace"), file=sys.stderr)
            raise
        finally:
            if server.poll() is None:
                if os.name == "nt":
                    command(["taskkill", "/PID", str(server.pid), "/T", "/F"], env, check=False)
                else:
                    os.killpg(server.pid, signal.SIGKILL)
                server.wait(timeout=15)
    print("Query, failure exit status, and foreground Ctrl+C passed", flush=True)


def main(package_name, version, scratch, node, *npm):
    scratch = Path(scratch)
    prefix = Path(os.environ["npm_config_prefix"])
    spec = f"{package_name}@{version}"
    assert_version(command([*npm, "exec", "--yes", "--", spec, "--version"]), version)
    print("npx passed", flush=True)
    command([*npm, "install", "--global", spec])
    node_modules = prefix / ("node_modules" if os.name == "nt" else "lib/node_modules")
    installed = node_modules / package_name / "musoq.mjs"
    launcher = [node, str(installed)]
    shim = [str(prefix / "bin/musoq")]
    if os.name == "nt":
        shim = [os.environ["ComSpec"], "/d", "/c", str(prefix / "musoq.cmd")]
    assert_version(command([*shim, "--version"]), version)
    print("Global npm installation passed", flush=True)

    resolver = """
const paths = { paths: [process.argv[1]] };
const name = process.platform === 'win32' ? 'win32-x64' :
    process.report.getReport().header.glibcVersionRuntime ? 'linux-x64' : 'linux-x64-musl';
const candidates = ['win32-x64', 'linux-x64', 'linux-arm64', 'linux-x64-musl'];
const installed = candidates.filter(candidate => {
    try { require.resolve('@musoq/' + candidate + '/package.json', paths); return true; }
    catch (error) { if (error.code !== 'MODULE_NOT_FOUND') throw error; return false; }
});
if (installed.length !== 1 || installed[0] !== name) throw Error('Incorrect npm platform selection: ' + installed);
const manifest = require.resolve('@musoq/' + name + '/package.json', paths);
const binary = process.platform === 'win32' ? 'Musoq.exe' : 'Musoq';
console.log(require('node:path').join(require('node:path').dirname(manifest), 'native', binary));
"""
    native = Path(command([node, "-e", resolver, str(installed.parent)]).stdout.strip())
    print(f"Selected {native.parent.parent.name}", flush=True)
    assert_server(launcher, shim, native, scratch, version)

    launcher_only = scratch / "launcher-only"
    launcher_only.mkdir()
    for name in ("musoq.mjs", "platforms.mjs", "package.json"):
        shutil.copyfile(installed.with_name(name), launcher_only / name)
    command([*npm, "uninstall", "--global", package_name])
    if installed.exists() or native.exists():
        raise ValueError("npm uninstall left Musoq package files installed")
    omitted = command([node, str(launcher_only / "musoq.mjs"), "--version"], check=False)
    if omitted.returncode == 0 or "--include=optional" not in omitted.stderr:
        raise ValueError(f"Expected a missing optional dependency diagnostic, got {omitted.stderr}")
    print("Uninstall and missing optional dependency diagnostic passed", flush=True)


if __name__ == "__main__":
    if sys.argv[1] == "--interrupt":
        interrupt_windows(int(sys.argv[2]))
    elif sys.argv[1] == "--console":
        sys.exit(run_windows_console(sys.argv[2:]))
    else:
        main(*sys.argv[1:])
