#!/usr/bin/env python3
"""
VPN Bridge Server — runs as a systemd service OUTSIDE the web server's
sandboxed mount namespace.  It listens on a Unix socket and executes
bash / python commands on behalf of the PHP web panel.
"""

import socket, subprocess, base64, os, json, sys, signal, logging, shutil, hashlib, tempfile, time

SOCK_PATH = '/tmp/vpn-bridge.sock'
KYT_VENV_PYTHON = '/usr/bin/kyt/.venv/bin/python'
LICENSE_DIR = '/etc/panelxray'
MANIFEST_CACHE_TTL = 30.0
_MANIFEST_CACHE = {'ts': 0.0, 'mtime': 0.0, 'err': None}


def verify_signed_manifest_cached(license_dir=LICENSE_DIR):
    """Verify ECDSA-signed manifest & SHA-256 of critical files (cached 30s in-memory)."""
    manifest_b64 = os.path.join(license_dir, 'manifest.b64')
    manifest_sig = os.path.join(license_dir, 'manifest.sig')
    pub_pem = os.path.join(license_dir, 'license_pub.pem')

    if not os.path.isfile(manifest_b64) and not os.path.isfile(manifest_sig):
        return None
    if not (os.path.isfile(manifest_b64) and os.path.isfile(manifest_sig) and os.path.isfile(pub_pem)):
        return 'LICENSE_TAMPERED: File integrity manifest tidak lengkap.'

    try:
        mtime = max(os.path.getmtime(manifest_b64), os.path.getmtime(manifest_sig))
    except OSError:
        mtime = 0.0

    now = time.monotonic()
    if (
        _MANIFEST_CACHE['mtime'] == mtime
        and (now - _MANIFEST_CACHE['ts']) < MANIFEST_CACHE_TTL
        and _MANIFEST_CACHE['ts'] > 0.0
    ):
        return _MANIFEST_CACHE['err']

    err = _verify_signed_manifest_uncached(pub_pem, manifest_b64, manifest_sig)
    _MANIFEST_CACHE['ts'] = now
    _MANIFEST_CACHE['mtime'] = mtime
    _MANIFEST_CACHE['err'] = err
    return err


def _verify_signed_manifest_uncached(pub_pem, manifest_b64, manifest_sig):
    tmp_dir = None
    try:
        with open(manifest_b64, 'r', encoding='utf-8') as f:
            raw_json = base64.b64decode(f.read().strip())
        with open(manifest_sig, 'r', encoding='utf-8') as f:
            raw_sig = base64.b64decode(f.read().strip())
    except Exception:
        return 'LICENSE_TAMPERED: Format integrity manifest tidak valid.'

    openssl_bin = shutil.which('openssl')
    if openssl_bin:
        try:
            tmp_dir = tempfile.mkdtemp(prefix='px-bridge-mf-')
            p_json = os.path.join(tmp_dir, 'manifest.json')
            p_sig = os.path.join(tmp_dir, 'manifest.sig')
            with open(p_json, 'wb') as f:
                f.write(raw_json)
            with open(p_sig, 'wb') as f:
                f.write(raw_sig)
            proc = subprocess.run(
                [openssl_bin, 'dgst', '-sha256', '-verify', pub_pem, '-signature', p_sig, p_json],
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                timeout=5,
                check=False,
            )
            if proc.returncode != 0:
                return 'LICENSE_TAMPERED: Tanda tangan ECDSA P-256 pada integrity manifest tidak valid.'
        except Exception:
            return 'LICENSE_TAMPERED: Gagal memverifikasi tanda tangan integrity manifest.'
        finally:
            if tmp_dir:
                shutil.rmtree(tmp_dir, ignore_errors=True)

    try:
        data = json.loads(raw_json.decode('utf-8'))
        files = data.get('files') if isinstance(data, dict) else None
        if not isinstance(files, dict) or not files:
            return 'LICENSE_TAMPERED: Payload integrity manifest kosong.'
    except Exception:
        return 'LICENSE_TAMPERED: JSON integrity manifest rusak.'

    has_webpanel = os.path.isfile('/var/www/webpanel-mvc/.env')
    has_bridge = os.path.isfile('/usr/local/bin/vpn-bridge.py')

    for path, expected in files.items():
        if not isinstance(path, str) or not isinstance(expected, str):
            continue
        if path.startswith('/var/www/webpanel-mvc/') and not has_webpanel:
            continue
        if path == '/usr/local/bin/vpn-bridge.py' and not has_bridge:
            continue
        if not os.path.isfile(path):
            return f'LICENSE_TAMPERED: File kritis hilang ({path}).'
        try:
            with open(path, 'rb') as tf:
                actual = hashlib.sha256(tf.read()).hexdigest()
        except OSError:
            return f'LICENSE_TAMPERED: File kritis tidak terbaca ({path}).'
        if actual != expected.lower().strip():
            return f'LICENSE_TAMPERED: Modifikasi ilegal terdeteksi pada {path}.'

    return None


def check_license_bridge_guard(mode, cmd):
    """Fail-closed guard inside root bridge: block operational commands if license is revoked or missing."""
    stripped = (cmd or '').strip()
    if mode == 'bash':
        # Always allow license recovery sync and kernel DMI UUID read for www-data verification
        if stripped.startswith('/usr/local/sbin/panelxray-license-sync ') or stripped.startswith('panelxray-license-sync '):
            return None
        if '/sys/class/dmi/id/product_uuid' in stripped and len(stripped) < 120:
            return None

    revoked_path = os.path.join(LICENSE_DIR, 'lease.revoked')
    if os.path.isfile(revoked_path):
        try:
            with open(revoked_path, 'r', encoding='utf-8', errors='replace') as f:
                reason = f.read().strip() or 'Lisensi PanelXray telah dicabut.'
        except Exception:
            reason = 'Lisensi PanelXray telah dicabut.'
        return f'LICENSE_REVOKED: {reason}'

    for req_name in ('license_pub.pem', 'lease.b64', 'lease.sig'):
        if not os.path.isfile(os.path.join(LICENSE_DIR, req_name)):
            return f'LICENSE_MISSING: File {req_name} tidak ditemukan di {LICENSE_DIR}.'

    manifest_err = verify_signed_manifest_cached(LICENSE_DIR)
    if manifest_err:
        return manifest_err

    return None


def resolve_python_bin():
    """Use kyt venv Python if installed, otherwise fall back to system python3."""
    if os.path.isfile(KYT_VENV_PYTHON) and os.access(KYT_VENV_PYTHON, os.X_OK):
        return KYT_VENV_PYTHON
    if sys.executable and os.path.isfile(sys.executable) and os.access(sys.executable, os.X_OK):
        return sys.executable
    return shutil.which('python3') or 'python3'

logging.basicConfig(
    level=logging.INFO,
    format='%(asctime)s [vpn-bridge] %(levelname)s %(message)s'
)

ENV = {
    **os.environ,
    'PATH': '/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:/usr/bin/kyt',
    'TERM': 'xterm',
    'HOME': '/root',
}


def handle(raw_data):
    try:
        req = json.loads(raw_data)
        cmd_b64 = req.get('cmd', '')
        mode = req.get('mode', 'bash')
        stdin_b64 = req.get('stdin', '')

        cmd = base64.b64decode(cmd_b64).decode('utf-8', errors='replace')
        stdin_data = base64.b64decode(stdin_b64).decode('utf-8', errors='replace') if stdin_b64 else None

        logging.info("mode=%s cmd=%s", mode, cmd[:200])

        lock_err = check_license_bridge_guard(mode, cmd)
        if lock_err:
            logging.warning("blocked by license guard: %s", lock_err)
            return json.dumps({
                'rc': 403,
                'stdout': '',
                'stderr': lock_err,
            })

        if mode == 'python':
            python_bin = resolve_python_bin()
            proc = subprocess.run(
                [python_bin, '-c', cmd],
                capture_output=True, text=True, timeout=60,
                input=stdin_data,
                env=ENV,
            )
        else:
            proc = subprocess.run(
                ['bash', '-c', cmd],
                capture_output=True, text=True, timeout=180,
                input=stdin_data,
                env=ENV,
            )

        logging.info("rc=%d stdout=%s", proc.returncode, (proc.stdout or '')[:200])
        if proc.stderr:
            logging.info("stderr=%s", proc.stderr[:200])

        return json.dumps({
            'rc': proc.returncode,
            'stdout': proc.stdout or '',
            'stderr': proc.stderr or '',
        })

    except subprocess.TimeoutExpired:
        return json.dumps({'rc': 124, 'stdout': '', 'stderr': 'Command timed out'})
    except Exception as e:
        logging.exception("handle error")
        return json.dumps({'rc': -1, 'stdout': '', 'stderr': str(e)})


def main():
    # Clean up old socket
    if os.path.exists(SOCK_PATH):
        os.unlink(SOCK_PATH)

    server = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    server.bind(SOCK_PATH)
    os.chmod(SOCK_PATH, 0o777)  # Allow www-data to connect
    server.listen(5)
    server.settimeout(None)

    logging.info("VPN Bridge listening on %s", SOCK_PATH)

    def cleanup(signum, frame):
        logging.info("Shutting down...")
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

        try:
            # Read all data from client (client shuts down write end when done)
            chunks = []
            while True:
                chunk = conn.recv(65536)
                if not chunk:
                    break
                chunks.append(chunk)
            raw = b''.join(chunks).decode('utf-8', errors='replace')

            # Process and send response
            result = handle(raw)
            conn.sendall(result.encode('utf-8'))
        except Exception as e:
            logging.exception("connection error")
            try:
                conn.sendall(json.dumps({'rc': -1, 'stdout': '', 'stderr': str(e)}).encode())
            except:
                pass
        finally:
            try:
                conn.close()
            except:
                pass


if __name__ == '__main__':
    main()
