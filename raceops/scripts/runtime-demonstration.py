"""Run Phase 6B checks against a disposable, uniquely named Compose project."""

import argparse
from datetime import datetime, timezone
import gzip
import io
import json
from pathlib import Path
import secrets
import shutil
import socket
import subprocess
import tarfile
import tempfile
import time
from urllib.error import HTTPError, URLError
from urllib.request import build_opener, ProxyHandler, Request


def timestamp():
    return datetime.now(timezone.utc).isoformat()


def log(message):
    print(f"{timestamp()} {message}", flush=True)


def output(*args):
    return subprocess.check_output(args, text=True).strip()


def inspect(kind, name):
    return json.loads(output("docker", kind, "inspect", name))[0]


def wait_ready(container, seconds=30):
    deadline = time.monotonic() + seconds
    while time.monotonic() < deadline:
        state = inspect("container", container)["State"]
        if state["Running"] and state["Health"]["Status"] == "healthy":
            log(f"container={container} health=healthy")
            return
        time.sleep(1)
    raise RuntimeError(f"Health deadline exceeded for {container}")


def check_no_secret(payload, marker):
    if marker in payload:
        raise RuntimeError("The generated database password was found; output suppressed")


def audit_image(image, marker, stage):
    # Check metadata and all members of the saved image, including gzip layers.
    check_no_secret(output("docker", "image", "inspect", image).encode(), marker)
    archive_path = stage / "api-image.tar"
    subprocess.run(["docker", "image", "save", "-o", archive_path, image], check=True)
    with tarfile.open(archive_path) as archive:
        for member in archive:
            if not member.isfile():
                continue
            with io.BufferedReader(archive.extractfile(member)) as content:
                reader = gzip.GzipFile(fileobj=content) if content.peek(2).startswith(b"\x1f\x8b") else content
                previous = b""
                while chunk := reader.read(1024 * 1024):
                    check_no_secret(previous + chunk, marker)
                    previous = chunk[-(len(marker) - 1):]
                if reader is not content:
                    reader.close()
    archive_path.unlink()
    subprocess.run([
        "docker", "run", "--rm", "--network", "none", "--read-only",
        "--cap-drop", "ALL", "--security-opt", "no-new-privileges:true",
        "--entrypoint", "python", image, "-c",
        "from pathlib import Path; assert not Path('/run/secrets/db_password').exists()",
    ], check=True)
    log("Generated password absent from image archive and image metadata; secret path absent without mount")


def security(project, ids, image, volume):
    expected_networks = {
        "api": {f"{project}_edge", f"{project}_data"},
        "proxy": {f"{project}_edge"},
        "db": {f"{project}_data"},
    }
    limits = {"api": (256, 1000000000, 128), "db": (256, 1000000000, 128), "proxy": (128, 500000000, 64)}
    services = {service: inspect("container", cid) for service, cid in ids.items()}
    edge, data = f"{project}_edge", f"{project}_data"
    assert inspect("network", data)["Internal"]
    for service, container in services.items():
        host = container["HostConfig"]
        bindings = host.get("PortBindings") or {}
        if service == "proxy":
            assert set(bindings) == {"8080/tcp"} and len(bindings["8080/tcp"]) == 1
            assert bindings["8080/tcp"][0]["HostIp"] == "127.0.0.1"
        else:
            assert not bindings
        assert set(container["NetworkSettings"]["Networks"]) == expected_networks[service]
        assert host["ReadonlyRootfs"] and not host["Privileged"] and host["CapDrop"] == ["ALL"]
        assert "no-new-privileges:true" in host["SecurityOpt"]
        actual_limits = host["Memory"] // (1024 * 1024), host["NanoCpus"], host["PidsLimit"]
        assert actual_limits == limits[service]
        assert all("docker.sock" not in m["Source"] and "docker.sock" not in m["Destination"]
                   for m in container["Mounts"])
        log(f"{service} id={ids[service]} root_readonly=true cap_drop=ALL "
            f"cap_add={host.get('CapAdd')} no_new_privileges=true "
            f"MiB/nanoCPU/PIDs={actual_limits} ports={bindings} networks={sorted(expected_networks[service])}")
    mounts = {m["Destination"]: m for m in services["db"]["Mounts"]}
    assert mounts["/var/lib/postgresql/data"]["Name"] == volume
    assert mounts["/var/lib/postgresql/data"]["RW"]
    for service in ("api", "db"):
        mount = next(m for m in services[service]["Mounts"] if m["Destination"] == "/run/secrets/db_password")
        assert not mount["RW"]

    api_status = output("docker", "exec", ids["api"], "python", "-c", """
import errno
from pathlib import Path
status = dict(line.split(':', 1) for line in Path('/proc/1/status').read_text().splitlines() if ':' in line)
for field in ('Uid', 'Gid'):
    assert status[field].split() == ['10001'] * 4
for field in ('CapEff', 'CapBnd', 'CapPrm'):
    assert int(status[field], 16) == 0
assert status['NoNewPrivs'].strip() == '1'
assert b'gunicorn' in Path('/proc/1/cmdline').read_bytes()
print('Gunicorn PID1 UID/GID=10001 CapEff=CapBnd=CapPrm=0 NoNewPrivs=1')
for destination in ('/var/tmp/raceops-phase6b-probe', '/app/raceops-phase6b-probe'):
    try:
        Path(destination).touch(exist_ok=False)
    except OSError as error:
        assert error.errno == errno.EROFS, error
        print(f'{destination}: rejected errno={error.errno} (EROFS)')
    else:
        raise AssertionError(f'Unexpected write: {destination}')
temporary = Path('/tmp/raceops-phase6b-probe')
temporary.write_text('fixture')
temporary.unlink()
print('/tmp: write and removal succeeded')
""")
    for line in api_status.splitlines():
        log(line)

    addresses = {
        "api": services["api"]["NetworkSettings"]["Networks"][edge]["IPAddress"],
        "db": services["db"]["NetworkSettings"]["Networks"][data]["IPAddress"],
    }
    output("docker", "exec", ids["api"], "python", "-c",
           "import socket; socket.create_connection(('db', 5432), timeout=3).close()")
    log("API → PostgreSQL private TCP 5432 succeeded")
    probe = output(
        "docker", "run", "--rm", "--network", edge, "--read-only", "--cap-drop", "ALL",
        "--security-opt", "no-new-privileges:true", "--entrypoint", "python", image, "-c", """
import socket, sys
socket.create_connection((sys.argv[1], 8000), timeout=3).close()
print('edge-only probe → API TCP 8000 succeeded')
try:
    with socket.create_connection((sys.argv[2], 5432), timeout=3):
        raise AssertionError('edge-only probe reached PostgreSQL')
except OSError as error:
    print(f'edge-only probe → PostgreSQL TCP 5432 denied: {type(error).__name__} errno={error.errno}')
""", addresses["api"], addresses["db"],
    )
    for line in probe.splitlines():
        log(line)


def exercise(compose, project, ids, marker):
    binding = output(*compose, "port", "proxy", "8080")
    assert binding.startswith("127.0.0.1:")
    log(f"proxy_binding={binding}")
    opener = build_opener(ProxyHandler({}))

    def request(method, path, status, payload=None):
        data = None if payload is None else json.dumps(payload).encode()
        query = Request("http://" + binding + path, data=data, method=method,
                        headers={"Content-Type": "application/json"})
        try:
            response = opener.open(query, timeout=6)
        except HTTPError as error:
            response = error
        with response:
            body = response.read()
            check_no_secret(body, marker)
            log(f"{method} {path} HTTP {response.status} {body.decode().strip()}".rstrip())
            assert response.status == status
            return json.loads(body) if body else None

    assert request("GET", "/healthz", 200) == {"status": "ok"}
    assert request("GET", "/readyz", 200) == {"status": "ready"}
    assert request("GET", "/version", 200)["version"] == "0.1.0+dirty"
    collection = "/api/equipment"
    original = request("POST", collection, 201, {
        "name": "Casque phase 6B", "category": "Protection", "status": "available",
    })
    item = f"{collection}/{original['id']}"
    assert request("GET", item, 200) == original
    db, api = ids["db"], ids["api"]

    for service, container in ids.items():
        assert output(*compose, "ps", "-aq", service) == container
    subprocess.run(["docker", "stop", "--time", "15", db], check=True, stdout=subprocess.DEVNULL)
    state = inspect("container", db)["State"]
    log(f"PostgreSQL id={db} state={state['Status']} exit={state['ExitCode']} finished={state['FinishedAt']}")
    assert state["Status"] == "exited"
    assert inspect("container", api)["State"]["Running"]
    assert request("GET", "/healthz", 200) == {"status": "ok"}
    request("GET", "/readyz", 503)

    subprocess.run(["docker", "start", db], check=True, stdout=subprocess.DEVNULL)
    wait_ready(db)
    wait_ready(api)
    assert request("GET", "/readyz", 200) == {"status": "ready"}
    assert request("GET", item, 200) == original
    changed = {"status": "maintenance"}
    assert request("PATCH", item, 200, changed) == {**original, **changed}
    assert request("GET", collection, 200) == {"equipment": [{**original, **changed}]}
    log("Same PostgreSQL, API and proxy after database recovery; original equipment verified")
    for service, container in ids.items():
        assert output(*compose, "ps", "-aq", service) == container

    assert request("GET", "/healthz", 200) == {"status": "ok"}
    assert request("GET", "/readyz", 200) == {"status": "ready"}
    started = time.monotonic()
    log(f"Sending only SIGTERM to Gunicorn PID 1: project={project} api={api} deadline=15s")
    subprocess.run(["docker", "kill", "--signal=TERM", api], check=True, stdout=subprocess.DEVNULL, timeout=5)
    result = subprocess.run(["docker", "wait", api], check=True, capture_output=True, text=True, timeout=15)
    duration = time.monotonic() - started
    state = inspect("container", api)["State"]
    log(f"SIGTERM duration_seconds={duration:.3f} docker_wait_exit={result.stdout.strip()} "
        f"container_exit={state['ExitCode']} oom_killed={state['OOMKilled']} finished={state['FinishedAt']}")
    assert not state["Running"] and not state["OOMKilled"]
    assert result.stdout.strip() == "0" and state["ExitCode"] == 0 and duration <= 15
    for service, container in ids.items():
        log_bytes = subprocess.run(["docker", "logs", "--timestamps", container], check=True,
                                   stdout=subprocess.PIPE, stderr=subprocess.STDOUT).stdout
        check_no_secret(log_bytes, marker)
        if service == "api":
            for message in (b"Handling signal: term", b"Worker exiting", b"Shutting down: Master"):
                assert message in log_bytes, f"Missing Gunicorn log marker {message!r}"
            for line in log_bytes.decode().splitlines():
                if any(marker in line for marker in ("Handling signal: term", "Worker exiting", "Shutting down: Master")):
                    log(f"Gunicorn {line}")
    log("No SIGKILL or Docker stop fallback used for API; generated password absent from all three container logs")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("image", help="Local Phase 6A image tagged 0.1.0+dirty")
    parser.add_argument("--port", type=int, default=0, help="Loopback port; 0 asks Docker to assign one")
    args = parser.parse_args()
    if not 0 <= args.port <= 65535:
        parser.error("port outside 0–65535")
    if args.port:
        with socket.socket() as test_socket:
            test_socket.bind(("127.0.0.1", args.port))

    image_info = inspect("image", args.image)
    image = image_info["Id"]
    labels = image_info["Config"]["Labels"]
    assert labels["org.opencontainers.image.version"] == "0.1.0+dirty"
    log(f"local_image_id={image} OCI labels={labels['org.opencontainers.image.version']} "
        f"base_revision={labels['org.opencontainers.image.revision']}")
    log(output("docker", "version", "--format", "Docker client={{.Client.Version}} server={{.Server.Version}}"))
    log(output("docker", "compose", "version"))
    project = f"raceops-phase6b-{secrets.token_hex(8)}"
    volume = f"{project}_db-data"
    root = Path(__file__).resolve().parents[1]
    assert not output("docker", "ps", "-aq", "--filter", f"label=com.docker.compose.project={project}")
    assert volume not in output("docker", "volume", "ls", "--format", "{{.Name}}").splitlines()

    with tempfile.TemporaryDirectory(prefix="raceops-phase6b-") as directory:
        stage = Path(directory).resolve()
        for filename in ("compose.yaml", "nginx.conf", "schema.sql"):
            shutil.copyfile(root / filename, stage / filename)
        secret_dir = stage / "secrets"
        secret_dir.mkdir(mode=0o700)
        marker = secrets.token_hex(32).encode()
        password = secret_dir / "db_password"
        password.write_bytes(marker + b"\n")
        password.chmod(0o440)
        overlay = stage / "compose.phase6b.yaml"
        port = str(args.port) if args.port else ""
        overlay.write_text(
            "services:\n  proxy:\n    ports: !override\n"
            f'      - "127.0.0.1:{port}:8080"\n  api:\n    build: !reset null\n'
            f'    image: "{image}"\n    group_add: !override\n      - "{password.stat().st_gid}"\n',
            encoding="utf-8",
        )
        compose = ["docker", "compose", "-p", project, "-f", str(stage / "compose.yaml"), "-f", str(overlay)]
        # The base Compose interpolation happens before the overlay.
        env_file = stage / "compose.env"
        env_file.write_text(f"RACEOPS_SECRET_GID={password.stat().st_gid}\n", encoding="utf-8")
        compose[2:2] = ["--env-file", str(env_file)]
        model = json.loads(output(*compose, "config", "--format", "json"))
        assert model["name"] == project and model["volumes"]["db-data"]["name"] == volume
        assert not model["volumes"]["db-data"].get("external")
        assert model["services"]["api"]["image"] == image and "build" not in model["services"]["api"]
        audit_image(image, marker, stage)
        try:
            log(f"starting project={project} dedicated_named_volume={volume}")
            subprocess.run([*compose, "up", "-d", "--no-build", "--wait", "--wait-timeout", "120"], check=True)
            ids = {service: output(*compose, "ps", "-q", service) for service in ("api", "proxy", "db")}
            for service, cid in ids.items():
                container = inspect("container", cid)
                container_labels = container["Config"]["Labels"]
                assert container_labels["com.docker.compose.project"] == project
                assert container_labels["com.docker.compose.project.working_dir"] == str(stage)
                assert container_labels["com.docker.compose.service"] == service
                wait_ready(cid)
            assert inspect("container", ids["api"])["Image"] == image
            security(project, ids, image, volume)
            exercise(compose, project, ids, marker)
        finally:
            subprocess.run([*compose, "down"], check=True)
            log(f"Removed isolated containers/networks; retained new test volume={volume}")
    log("result=PASS")


if __name__ == "__main__":
    main()
