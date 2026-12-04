#!/usr/bin/env python3
"""Drive the macOS app and an iOS simulator app against one loopback WebDAV server.

Both real application processes are built from a throwaway copy of the workspace that
only adds a probe: TodoStore writes its database into a scratch folder, connects to the
WebDAV server from an environment variable, and mirrors each command from a file into
add / edit / delete, reporting its items back as JSON. Sync code itself is untouched.

Usage:
    python3 scripts/test-webdav-cross.py [--device <name-or-udid>] [--keep]
"""
import argparse
import json
import os
import secrets
import shutil
import socket
import subprocess
import sys
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "scripts"))
import local_config  # noqa: E402 - helper beside this script

WORK = ROOT / "build/webdav-cross"
# A separate bundle identifier keeps QA data out of the real app container.
BUNDLE_ID = local_config.resolve()["NOTCHTODO_BUNDLE_ID"] + ".crossqa"
CASE_TIMEOUT = 210

PROBE = '''import Foundation

@MainActor enum QAProbe {
    static var storage: URL {
        #if os(macOS)
        return URL(fileURLWithPath: ProcessInfo.processInfo.environment["QA_ROOT"]!).appendingPathComponent("tasks.sqlite")
        #else
        return URL.documentsDirectory.appendingPathComponent("tasks.sqlite")
        #endif
    }

    static var folder: URL {
        #if os(macOS)
        return URL(fileURLWithPath: ProcessInfo.processInfo.environment["QA_ROOT"]!)
        #else
        return URL.documentsDirectory
        #endif
    }

    static func run(_ store: TodoStore) async {
        do {
            let endpoint = try WebDAVEndpoint(address: ProcessInfo.processInfo.environment["QA_DAV"]!, username: "")
            precondition(store.configureSync(provider: .webDAV, endpoint: endpoint))
            store.setCloudEnabled(true)
            var last = ""
            var written: UUID?
            while true {
                let command = (try? String(contentsOf: folder.appendingPathComponent("command"), encoding: .utf8)) ?? ""
                if command != last {
                    let parts = command.components(separatedBy: "|")
                    let title = parts.last!
                    func find() -> TodoItem? {
                        if let written, let item = store.items.first(where: { $0.id == written }) { return item }
                        return store.active.first { $0.title == title || $0.title == title + " edited" }
                    }
                    switch parts[0] {
                    case "add":
                        written = store.add(title: title, notes: "initial")
                    case "edit":
                        var item = find()!
                        item.title += " edited"
                        item.notes = "changed on writer"
                        item.isCompleted = true
                        precondition(store.update(item))
                    case "delete":
                        precondition(store.delete(find()!))
                    default: break
                    }
                    last = command
                }
                let data = try JSONSerialization.data(withJSONObject: [
                    "ack": last, "status": store.cloudSync.status.message(.english),
                    "items": store.items.map { ["title": $0.title, "notes": $0.notes, "id": $0.id.uuidString,
                                                "complete": $0.isCompleted, "deleted": $0.deletedAt != nil] as [String: Any] },
                    "visible": store.active.map(\\.id.uuidString)
                ] as [String: Any])
                try data.write(to: folder.appendingPathComponent("observed.json"), options: .atomic)
                try await Task.sleep(for: .milliseconds(250))
            }
        } catch { print("QA probe failed", error) }
    }
}
'''


def log(message):
    print(message, flush=True)


def prepare():
    work = WORK / "work"
    if work.exists():
        shutil.rmtree(work)
    for folder in ["Config", "NotchTodo"]:
        shutil.copytree(ROOT / folder, work / folder)
    (work / "scripts").mkdir()
    shutil.copy(ROOT / "scripts/generate_project.py", work / "scripts/generate_project.py")
    store = work / "NotchTodo/Core/TodoStore.swift"
    text = store.read_text()
    patches = [
        ('repository = TodoRepository(url: url ?? root.appendingPathComponent("NotchTodo/tasks.sqlite"))',
         "repository = TodoRepository(url: QAProbe.storage)"),
        ("            try reload()\n"
         "            if url == nil, archive.cloudEnabled == true { cloudSync.schedule() }",
         "            try reload()\n"
         "            Task { await QAProbe.run(self) }\n"
         "            if url == nil, archive.cloudEnabled == true { cloudSync.schedule() }"),
    ]
    for old, new in patches:
        if text.count(old) != 1:
            sys.exit(f"TodoStore.swift no longer matches the probe hook: {old!r}")
        text = text.replace(old, new, 1)
    store.write_text(text)
    (work / "NotchTodo/Core/QAProbe.swift").write_text(PROBE)
    (work / "Config/Local.xcconfig").write_text(
        "// QA identifiers for the cross-client WebDAV test.\n"
        f"NOTCHTODO_BUNDLE_ID = {BUNDLE_ID}\n"
        f"NOTCHTODO_LIVE_ACTIVITY_BUNDLE_ID = {BUNDLE_ID}.liveactivity\n"
        "NOTCHTODO_TEAM_ID =\n"
        f"NOTCHTODO_ICLOUD_CONTAINER = iCloud.{BUNDLE_ID}\n")
    subprocess.run([sys.executable, str(work / "scripts/generate_project.py")],
                   check=True, stdout=subprocess.DEVNULL)


def pick_device(name):
    data = json.loads(subprocess.check_output(
        ["xcrun", "simctl", "list", "devices", "available", "-j"], text=True))["devices"]
    candidates = []
    for runtime, devices in data.items():
        if "iOS" not in runtime:
            continue
        for device in devices:
            candidates.append((runtime, device))
    if name:
        for _, device in candidates:
            if name in (device["name"], device["udid"]):
                return device["udid"]
        sys.exit(f"No available iOS simulator matches {name!r}")
    booted = [d for _, d in candidates if d["state"] == "Booted" and d["name"].startswith("iPhone")]
    if booted:
        return booted[0]["udid"]
    iphones = [(runtime, d) for runtime, d in candidates if d["name"].startswith("iPhone")]
    if not iphones:
        sys.exit("No iPhone simulator runtime is installed")
    iphones.sort(key=lambda pair: pair[0])
    return iphones[-1][1]["udid"]


def ensure_booted(udid):
    if subprocess.run(["xcrun", "simctl", "bootstatus", udid], stdout=subprocess.DEVNULL,
                      stderr=subprocess.DEVNULL).returncode != 0:
        subprocess.run(["xcrun", "simctl", "boot", udid], check=True)
        subprocess.run(["xcrun", "simctl", "bootstatus", udid, "-b"], check=True,
                       stdout=subprocess.DEVNULL)


def package_cache(platform):
    cache = ROOT / f"build/{platform}/SourcePackages/checkouts"
    if cache.is_dir():
        return ["-clonedSourcePackagesDirPath", str(ROOT / f"build/{platform}/SourcePackages"),
                "-disableAutomaticPackageResolution", "-onlyUsePackageVersionsFromResolvedFile"]
    return []


def build(platform, udid):
    if platform == "mac":
        target = ["-scheme", "NotchTodo", "-destination", "platform=macOS,arch=arm64",
                  "CODE_SIGNING_ALLOWED=NO"]
    else:
        target = ["-scheme", "NotchTodo-iOS", "-sdk", "iphonesimulator",
                  "-destination", f"platform=iOS Simulator,id={udid}"]
    log(f"Building {platform} target…")
    subprocess.run(["xcodebuild", "-project", str(WORK / "work/NotchTodo.xcodeproj"), *target,
                    "-derivedDataPath", str(WORK / platform), "-configuration", "Debug", "-quiet",
                    *package_cache(platform), "build"],
                   check=True, stdout=open(WORK / f"{platform}-build.log", "w"))


def start_server(work):
    files = work / "server"
    files.mkdir()
    (files / "public").mkdir()
    secret = secrets.token_hex(24)
    subprocess.run(["/usr/sbin/htpasswd", "-icB", str(work / "users"), "tester"],
                   input=secret + "\n", text=True, check=True, stdout=subprocess.DEVNULL)
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        port = sock.getsockname()[1]
    modules = ["mpm_prefork", "unixd", "authn_core", "authn_file", "authz_core",
               "authz_user", "auth_basic", "dav", "dav_fs"]
    config = [f'LoadModule {m}_module /usr/libexec/apache2/mod_{m}.so' for m in modules]
    config += [f'ServerRoot "{work}"', f'Listen 127.0.0.1:{port}', "ServerName localhost", "KeepAlive Off",
               f'PidFile "{work}/pid"', f'ErrorLog "{work}/error.log"', f'DavLockDB "{work}/locks"',
               f'DocumentRoot "{files}"', f'<Directory "{files}">', 'DAV On', 'AuthType Basic',
               'AuthName "NotchTodo cross test"', f'AuthUserFile "{work}/users"', 'Require valid-user',
               '</Directory>', f'<Directory "{files}/public">', 'Require all granted', '</Directory>']
    (work / "httpd.conf").write_text("\n".join(config))
    server = subprocess.Popen(["/usr/sbin/httpd", "-X", "-f", str(work / "httpd.conf")])
    for _ in range(100):
        if server.poll() is not None:
            raise RuntimeError((work / "error.log").read_text())
        try:
            with socket.create_connection(("127.0.0.1", port), timeout=0.1):
                return server, f"http://127.0.0.1:{port}/public/", files
        except OSError:
            time.sleep(0.05)
    raise RuntimeError("The loopback Apache server did not start")


def launch(udid, mac_data, address):
    mac = WORK / "mac/Build/Products/Debug/NotchTodo.app/Contents/MacOS/NotchTodo"
    phone = WORK / "ios/Build/Products/Debug-iphonesimulator/NotchTodo-iOS.app"
    subprocess.run(["xcrun", "simctl", "uninstall", udid, BUNDLE_ID],
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    subprocess.run(["xcrun", "simctl", "install", udid, str(phone)], check=True,
                   stdout=subprocess.DEVNULL)
    ios_data = Path(subprocess.check_output(
        ["xcrun", "simctl", "get_app_container", udid, BUNDLE_ID, "data"], text=True).strip()) / "Documents"
    if (ios_data / "tasks.sqlite").exists():
        sys.exit("The iOS container is not empty; reinstall the QA bundle id")
    mac_data.mkdir()
    mac_log = open(WORK / "mac-app.log", "w")
    proc = subprocess.Popen([str(mac)], env={**os.environ, "QA_ROOT": str(mac_data), "QA_DAV": address},
                            stdout=mac_log, stderr=subprocess.STDOUT)
    subprocess.run(["xcrun", "simctl", "launch", udid, BUNDLE_ID],
                   env={**os.environ, "SIMCTL_CHILD_QA_DAV": address},
                   check=True, stdout=subprocess.DEVNULL)
    return proc, mac_data, ios_data, mac_log


def snapshot(folder):
    try:
        return json.loads((folder / "observed.json").read_bytes())
    except (FileNotFoundError, json.JSONDecodeError):
        return {}



def wait(folder, check, label, proc, timeout=CASE_TIMEOUT):
    start = time.monotonic()
    state = {}
    while time.monotonic() - start < timeout:
        state = snapshot(folder)
        if state and check(state):
            return state
        if proc.poll() is not None:
            raise RuntimeError(f"The macOS app exited during {label}; see {WORK / 'mac-app.log'}")
        time.sleep(0.25)
    raise RuntimeError(f"{label} timed out after {timeout}s; last snapshot: {json.dumps(state)[:900]}")


def drive(proc, mac_data, ios_data):
    for folder in (mac_data, ios_data):
        wait(folder, lambda s: s["status"] == "Up to date", "initial sync", proc)
    log("Both apps are running with the same WebDAV folder")

    results = []
    for source, target, name in ((mac_data, ios_data, "Mac"), (ios_data, mac_data, "iOS")):
        title = f"{name} QA task"
        item = None
        for action in ["add", "edit", "delete"]:
            shown = title if action == "add" else title + " edited"
            command = f"{action}|{title}"
            start = time.monotonic()
            (source / "incoming").write_text(command)
            (source / "incoming").replace(source / "command")
            own = wait(source, lambda s: s["ack"] == command, f"{name} {action}", proc)
            current = next(record for record in own["items"] if record["title"] == shown)
            if action == "add":
                item = current["id"]
            if current["id"] != item:
                raise RuntimeError(f"{name} {action} changed the item id")

            def check(state, shown=shown, action=action, item=item):
                found = [record for record in state["items"] if record["id"] == item]
                if not found:
                    return False
                record = found[0]
                return (record["title"] == shown
                        and record["notes"] == ("initial" if action == "add" else "changed on writer")
                        and record["complete"] == (action != "add")
                        and record["deleted"] == (action == "delete")
                        and ((item in state["visible"]) == (action != "delete")))

            seen = wait(target, check, f"{name} -> peer {action}", proc)
            if seen["status"] != "Up to date":
                raise RuntimeError(f"The peer reported {seen['status']} after {action}")
            seconds = round(time.monotonic() - start, 1)
            log(f"PASS {name} -> peer {action}: {seconds}s")
            results.append({"source": name, "action": action, "seconds": seconds})
            (WORK / "results.json").write_text(json.dumps(results, indent=2) + "\n")
    for folder in (mac_data, ios_data):
        wait(folder, lambda s: not s["visible"] and all(i["deleted"] for i in s["items"]),
             "final deleted list", proc)
    log("Both apps ended with no live items and every remaining record deleted")
    return results


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--device", help="Simulator name or UDID (default: the booted iPhone)")
    parser.add_argument("--keep", action="store_true", help="Keep the scratch copy under build/webdav-cross")
    args = parser.parse_args()

    udid = pick_device(args.device)
    ensure_booted(udid)
    WORK.mkdir(parents=True, exist_ok=True)
    prepare()
    build("mac", udid)
    build("ios", udid)

    with tempfile.TemporaryDirectory(prefix="notchtodo-cross-") as temporary:
        work = Path(temporary)
        server, address, files = start_server(work)
        proc = None
        mac_log = None
        ok = False
        try:
            proc, mac_data, ios_data, mac_log = launch(udid, work / "Mac data", address)
            results = drive(proc, mac_data, ios_data)
            if list(files.rglob("probe-*")):
                raise RuntimeError("The apps left probe files on the server")
            ok = True
            log(f"PASS: macOS app and iOS simulator app synced add, edit and delete both ways "
                f"({', '.join(str(r['seconds']) + 's' for r in results)})")
        finally:
            if proc and proc.poll() is None:
                proc.terminate()
                try:
                    proc.wait(timeout=10)
                except subprocess.TimeoutExpired:
                    proc.kill()
                    proc.wait()
            if mac_log:
                mac_log.close()
            subprocess.run(["xcrun", "simctl", "terminate", udid, BUNDLE_ID],
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            subprocess.run(["xcrun", "simctl", "uninstall", udid, BUNDLE_ID],
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            server.terminate()
            try:
                server.wait(timeout=10)
            except subprocess.TimeoutExpired:
                server.kill()
                server.wait()
    if not args.keep:
        shutil.rmtree(WORK / "work", ignore_errors=True)
    if not ok:
        sys.exit(1)


if __name__ == "__main__":
    main()
