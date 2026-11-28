#!/usr/bin/env python3
"""Run the app's WebDAV integration checks against an isolated loopback Apache server."""
from pathlib import Path
from tempfile import TemporaryDirectory
import os
import secrets
import socket
import subprocess
import time

root = Path(__file__).resolve().parent.parent
with TemporaryDirectory(prefix="notchtodo-dav-") as temporary:
    work = Path(temporary)
    files = work / "files"
    files.mkdir()
    (files / "public").mkdir()
    (files / "restricted").mkdir()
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
               'AuthName "NotchTodo local test"', f'AuthUserFile "{work}/users"', 'Require valid-user', '</Directory>',
               f'<Directory "{files}/public">', 'Require all granted', '</Directory>',
               f'<Directory "{files}/restricted">', 'Require all denied', '</Directory>']
    (work / "httpd.conf").write_text("\n".join(config))
    server = subprocess.Popen(["/usr/sbin/httpd", "-X", "-f", str(work / "httpd.conf")])
    try:
        for _ in range(100):
            if server.poll() is not None:
                raise RuntimeError((work / "error.log").read_text())
            try:
                with socket.create_connection(("127.0.0.1", port), timeout=0.1):
                    break
            except OSError:
                time.sleep(0.05)
        subprocess.run([str(root / "scripts/test.sh")], cwd=root, check=True, env={
            **os.environ, "NOTCHTODO_TEST_DAV": f"http://127.0.0.1:{port}/",
            "NOTCHTODO_TEST_DAV_PASSWORD": secret
        })
        assert not list(files.rglob("probe-*")), "Connection test left a probe on the server"
    finally:
        server.terminate()
        try:
            server.wait(timeout=10)
        except subprocess.TimeoutExpired:
            server.kill()
            server.wait()
