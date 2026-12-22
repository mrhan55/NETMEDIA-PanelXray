"""NETMEDIA WebPanel bridge: executes bash/python for the PHP panel as root.

Same wire protocol as the upstream bridge so VpnService.php keeps working:
  request  = JSON {"cmd": b64, "mode": "bash"|"python", "stdin": b64}
  response = JSON {"rc": int, "stdout": str, "stderr": str}
No license checks: the panel is ours.
"""
import base64
import json
import logging
import os
import signal
import socket
import subprocess
import sys

SOCK_PATH = os.environ.get("BRIDGE_SOCK", "/run/netmedia-webpanel/bridge.sock")
SOCK_GROUP = os.environ.get("BRIDGE_GROUP", "www-data")
TIMEOUT = int(os.environ.get("BRIDGE_TIMEOUT", "300"))

ENV = {
    **os.environ,
    "PATH": "/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin",
    "TERM": "xterm",
    "HOME": "/root",
    "LANG": "C.UTF-8",
}

logging.basicConfig(level=logging.INFO, format="%(asctime)s [bridge] %(levelname)s %(message)s")


def handle(raw: bytes) -> str:
    try:
        req = json.loads(raw.decode("utf-8"))
    except Exception as exc:
        return json.dumps({"rc": -1, "stdout": "", "stderr": f"bad request: {exc}"})

    mode = req.get("mode") or "bash"
    try:
        cmd = base64.b64decode(req.get("cmd") or "").decode("utf-8", "replace")
    except Exception as exc:
        return json.dumps({"rc": -1, "stdout": "", "stderr": f"bad cmd: {exc}"})
    stdin_b64 = req.get("stdin") or ""
    stdin_data = base64.b64decode(stdin_b64) if stdin_b64 else None

    if mode == "python":
        argv = [sys.executable or "python3", "-"]
    else:
        argv = ["/bin/bash", "-c", cmd] if cmd.strip() else ["/bin/true"]

    logging.info("mode=%s cmd=%s", mode, cmd[:160].replace("\n", " | "))
    try:
        proc = subprocess.run(
            argv,
            input=(cmd.encode() if mode == "python" else stdin_data),
            capture_output=True,
            timeout=TIMEOUT,
            env=ENV,
            text=False,
        )
        out = proc.stdout.decode("utf-8", "replace")
        err = proc.stderr.decode("utf-8", "replace")
        logging.info("rc=%d out=%s err=%s", proc.returncode, out[:160].replace("\n", " | "), err[:160].replace("\n", " | "))
        return json.dumps({"rc": proc.returncode, "stdout": out, "stderr": err})
    except subprocess.TimeoutExpired:
        return json.dumps({"rc": 124, "stdout": "", "stderr": "Command timed out"})
    except Exception as exc:  # never crash the daemon on one bad request
        logging.exception("handle error")
        return json.dumps({"rc": -1, "stdout": "", "stderr": str(exc)})


def main() -> None:
    os.makedirs(os.path.dirname(SOCK_PATH), exist_ok=True)
    if os.path.exists(SOCK_PATH):
        os.unlink(SOCK_PATH)

    server = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    server.bind(SOCK_PATH)
    try:
        import grp

        os.chown(SOCK_PATH, 0, grp.getgrnam(SOCK_GROUP).gr_gid)
    except Exception:
        logging.warning("could not chown socket to group %s", SOCK_GROUP)
    os.chmod(SOCK_PATH, 0o660)
    server.listen(16)
    logging.info("bridge listening on %s", SOCK_PATH)

    def cleanup(signum, frame):
        server.close()
        if os.path.exists(SOCK_PATH):
            os.unlink(SOCK_PATH)
        sys.exit(0)

    signal.signal(signal.SIGTERM, cleanup)
    signal.signal(signal.SIGINT, cleanup)

    while True:
        try:
            conn, _ = server.accept()
        except OSError:
            break
        with conn:
            chunks = []
            while True:
                data = conn.recv(65536)
                if not data:
                    break
                chunks.append(data)
            resp = handle(b"".join(chunks))
            conn.sendall(resp.encode())


if __name__ == "__main__":
    main()
