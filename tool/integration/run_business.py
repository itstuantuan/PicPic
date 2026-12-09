"""Start isolated mock services and run the Flutter business client integration test."""
from contextlib import ExitStack, contextmanager
from uuid import uuid4
import json
import os
from pathlib import Path
import socket
import subprocess
import tempfile
import time

root = Path(__file__).resolve().parents[2]
backend = Path(os.environ.get("VIITORCAM_GIN_DIR", root.parent / "ViitorCamBackendGin")).resolve()
@contextmanager
def test_database():
    name = "viitorcam_test_" + uuid4().hex
    user = os.environ.get("VIITORCAM_TEST_MYSQL_USER", "root")
    password = os.environ.get("VIITORCAM_TEST_MYSQL_PASSWORD", "")
    sock = os.environ.get("VIITORCAM_TEST_MYSQL_SOCKET")
    host = os.environ.get("VIITORCAM_TEST_MYSQL_HOST", "127.0.0.1")
    port = int(os.environ.get("VIITORCAM_TEST_MYSQL_PORT", "3306"))
    address = f"unix({sock})" if sock else f"tcp({host}:{port})"
    options = ["--protocol=socket", "--socket", sock] if sock else [
        "--protocol=tcp", "--host", host, "--port", str(port)]
    def sql(statement):
        subprocess.run(["mysql", *options, "--user", user, "--execute", statement],
                       env=dict(os.environ, MYSQL_PWD=password), check=True)
    sql(f"CREATE DATABASE {name}")
    try:
        yield f"{user}:{password}@{address}/{name}"
    finally:
        sql(f"DROP DATABASE {name}")


with tempfile.TemporaryDirectory() as work, ExitStack() as databases:
    binary = Path(work) / "gin"
    subprocess.run(["go", "build", "-o", str(binary), "."], cwd=backend, check=True)
    def port():
        with socket.socket() as sock:
            sock.bind(("127.0.0.1", 0))
            return sock.getsockname()[1]
    api, pay = port(), port()
    while pay == api:
        pay = port()
    config = json.loads((backend / "config.example.json").read_text())
    config.update(database=databases.enter_context(test_database()),
                  mockDatabase=databases.enter_context(test_database()),
                  listen=f"127.0.0.1:{api}", upstream=f"http://127.0.0.1:{pay}",
                  users={"fixture-alice": 1, "fixture-bob": 2})
    path = Path(work) / "config.json"
    path.write_text(json.dumps(config))
    processes = []
    try:
        for p, args in [(pay, ["mock"]), (api, [])]:
            proc = subprocess.Popen([binary, path, *args], cwd=work, env=dict(os.environ, GIN_MODE="release"))
            processes.append(proc)
            for _ in range(100):
                if proc.poll() is not None:
                    raise RuntimeError("Gin failed to start")
                try:
                    with socket.create_connection(("127.0.0.1", p), timeout=.1):
                        break
                except OSError:
                    time.sleep(.05)
        subprocess.run(["flutter", "test", "--no-pub", "tool/integration/business_flow_test.dart"],
                       cwd=root, env=dict(os.environ, VIITORCAM_TEST_GIN_URL=f"http://127.0.0.1:{api}"), check=True)
    finally:
        for proc in processes:
            proc.terminate()
            proc.wait()
