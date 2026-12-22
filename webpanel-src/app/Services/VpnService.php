<?php

namespace App\Services;

use Illuminate\Support\Facades\Log;

class VpnService
{
    const BRIDGE_SOCK = '/run/netmedia-webpanel/bridge.sock';

    public function __construct()
    {
        // No longer needs API URL — uses Unix socket bridge
    }

    /**
     * Send a command to the VPN Bridge service via Unix socket.
     *
     * @param string $cmd  The raw command/script string
     * @param string $mode 'bash' or 'python'
     * @param string|null $stdin Optional stdin data to pipe into the command
     * @return array ['success' => bool, 'output' => string, 'error' => string]
     */
    private function bridge($cmd, $mode = 'bash', $stdin = null)
    {
        $payload = json_encode([
            'cmd' => base64_encode($cmd),
            'mode' => $mode,
            'stdin' => $stdin ? base64_encode($stdin) : '',
        ]);

        $sock = @stream_socket_client('unix://' . self::BRIDGE_SOCK, $errno, $errstr, 10);
        if (!$sock) {
            Log::error("Bridge connect failed: [$errno] $errstr");
            return [
                'success' => false,
                'output' => '',
                'error' => "Bridge unavailable: $errstr"
            ];
        }

        // Send request
        fwrite($sock, $payload);
        stream_socket_shutdown($sock, STREAM_SHUT_WR);  // Signal end of request

        // Read response
        $response = stream_get_contents($sock);
        fclose($sock);

        $result = json_decode($response, true);
        if (!$result) {
            Log::error("Bridge invalid response: " . substr($response, 0, 200));
            return [
                'success' => false,
                'output' => '',
                'error' => 'Invalid bridge response'
            ];
        }

        $output = trim($result['stdout'] ?? '');
        $stderr = trim($result['stderr'] ?? '');
        $rc = $result['rc'] ?? -1;

        Log::info("Bridge [$mode] rc=$rc output=" . substr($output, 0, 500));
        if ($stderr) {
            Log::info("Bridge stderr: " . substr($stderr, 0, 300));
        }

        $errDetails = $stderr !== '' ? $stderr : $output;
        if ($errDetails !== '') {
            $errDetails = preg_replace('/\x1B(?:[@-Z\\-_]|\[[0-?]*[ -\/]*[@-~])/', '', $errDetails) ?? $errDetails;
            $errDetails = trim(preg_replace('/[\r\n]+/', ' ', $errDetails) ?? $errDetails);
        }

        return [
            'success' => ($rc === 0),
            'output' => $output,
            'error' => ($rc !== 0) ? ("Exit $rc" . ($errDetails !== '' ? ": $errDetails" : '')) : ''
        ];
    }

    /**
     * Execute a bash script via the bridge.
     */
    public function executeBash($scriptContent)
    {
        return $this->bridge($scriptContent, 'bash');
    }

    /**
     * Execute a bash command with stdin data piped in.
     */
    public function executeBashWithStdin($cmd, $stdinData)
    {
        return $this->bridge($cmd, 'bash', $stdinData);
    }

    /**
     * Execute a Python script via the bridge.
     */
    public function runPython($script)
    {
        return $this->bridge($script, 'python');
    }

    /**
     * Legacy execute method — now routes through executeBash.
     */
    public function execute($command, $args = [])
    {
        $cmdString = $command;
        foreach ($args as $arg) {
            $cmdString .= ' ' . escapeshellarg($arg);
        }
        return $this->executeBash($cmdString);
    }

    public function getAccounts($service = null)
    {
        // NETMEDIA: satu sumber kebenaran = /etc/netmedia-panel/users.db
        // (user|uuid|pass|expiry_epoch|protocols), plus status suspend di
        // /etc/netmedia-panel/suspended/<user>.
        $rowsRaw = trim($this->executeBash('netmedia-db rows')['output']);
        $suspRaw = trim($this->executeBash('ls -1 /etc/netmedia-panel/suspended 2>/dev/null')['output']);
        $suspended = array_filter(array_map('trim', explode("\n", $suspRaw)));
        $cfgRaw = trim($this->executeBash('grep -oE \'"email":? "[^"]+"\'' . " " . escapeshellarg('/etc/netmedia-panel/conf/config.json') . ' 2>/dev/null')['output']);
        $inCfg = [];
        foreach (array_filter(explode("\n", $cfgRaw)) as $m) {
            if (preg_match('/"email": ?"([^"]+)"/', $m, $mm)) $inCfg[$mm[1]] = true;
        }

        // user OS yang benar-benar ada (SSH/OVPN/ZVPN autentikasi lewat PAM)
        $osRaw = trim($this->executeBash('getent passwd')['output']);
        $osUsers = [];
        foreach (explode("\n", $osRaw) as $pwLine) {
            $f = explode(':', $pwLine);
            if (count($f) >= 3 && (int) $f[2] >= 1000 && $f[0] !== 'nobody') $osUsers[$f[0]] = true;
        }
        $now = time();

        $protoAlias = ['ssh' => 'ssh', 'vless' => 'vless', 'vmess' => 'vmess', 'trojan' => 'trojan', 'zvpn' => 'zvpn', 'ovpn' => 'ovpn'];
        $seen = [];
        $accounts = [];
        foreach (array_filter(explode("\n", $rowsRaw)) as $line) {
            $p = explode('|', trim($line));
            if (count($p) < 5) continue;
            [$user, $expEpoch] = [$p[0], (int) $p[3]];
            $protos = ($p[4] === 'all') ? 'ssh,vless,vmess,trojan,ovpn,zvpn' : $p[4];
            $has = array_flip(array_filter(array_map('trim', explode(',', $protos))));
            $isSusp = in_array($user, $suspended, true);
            $expiresAt = $expEpoch > 0 ? date('Y-m-d H:i:s', $expEpoch) : '';

            foreach ($protoAlias as $svc => $_) {
                if ($service !== null && $service !== $svc) continue;
                if ($svc === 'ssh') {
                    // SSH mengikuti user OS, bukan kolom protokol
                    if (!isset($osUsers[$user])) continue;
                } elseif ($svc === 'zvpn') {
                    // ZVPN = akun PAM/OS (sama seperti SSH), tampilkan jika user ada di OS
                    if (!isset($osUsers[$user])) continue;
                } elseif (!isset($has[$svc])) {
                    continue;
                }
                // Deduplicate by username+proto
                $key = $user . '|' . $svc;
                if (isset($seen[$key])) continue;
                $seen[$key] = true;

                $expired = $expEpoch > 0 && $expEpoch < $now;
                $active = !$isSusp && !$expired;
                if ($svc !== 'ssh' && !isset($inCfg[$user])) $active = false; // tidak ada di config = tidak aktif
                $accounts[] = [
                    'service' => $svc,
                    'username' => $user,
                    'active' => $active ? 1 : 0,
                    'created_at' => '',
                    'expires_at' => $expiresAt,
                    'ip_limit' => 0, // 0 = unlimited, mengikuti skema limit kita
                    'quota' => 0,
                    'suspend_reason' => $isSusp ? 'manual' : '',
                ];
            }
        }

        return $accounts;
    }

    public function bugList()
    {
        // NETMEDIA: daftar bug dari bugs.db untuk dropdown SNI.
        // Format baris: id|label|category|host|addr|sni|alpn|insec|path|nets|note
        // category: sni (beda host header), ws (WebSocket), wc (Wildcard / bug.domain)
        $out = trim($this->executeBash('netmedia-db bugs')['output']);
        $list = [];
        foreach (array_filter(explode("\n", $out)) as $line) {
            $f = explode('|', trim($line));
            if (count($f) >= 2 && ($f[0] ?? '') !== '') {
                $type = strtolower($f[2] ?? 'sni');
                // Normalize type labels for display
                $typeLabel = match ($type) {
                    'ws' => 'WS',
                    'wc' => 'WC',
                    'sni', '' => 'SNI',
                    default => strtoupper($type),
                };
                $list[] = [
                    'id' => $f[0],
                    'name' => $f[1] ?? $f[0],
                    'label' => $f[1] ?? $f[0],
                    'type' => $typeLabel,
                    'type_raw' => $type,
                    'host' => $f[3] ?? '',
                    'nets' => $f[9] ?? '',
                ];
            }
        }
        return $list;
    }

    public function saveSni($username, $sni)
    {
        if ($sni === null || $sni === '') return;
        $this->executeBash('mkdir -p /etc/netmedia-panel/sni && printf %s ' . escapeshellarg($sni) . ' > /etc/netmedia-panel/sni/' . escapeshellarg($username));
    }

    public function getAccountConfig($service, $username)
    {
        $script = <<<PYTHON
import json
import os

service = "{$service}"
username = "{$username}"

domain = ''
try:
    with open('/etc/netmedia-panel/env', 'r', encoding='utf-8', errors='ignore') as f:
        for ln in f:
            if ln.startswith('DOMAIN='):
                domain = ln.split('=', 1)[1].strip().strip('"').strip("'")
except Exception:
    pass
if not domain:
    try:
        with open('/etc/xray/domain', 'r') as f:  # NETMEDIA: domain stay di /etc/netmedia-panel/env; ini fallback
            domain = f.read().strip()
    except Exception:
        domain = ''

uuid = ''
password = ''
quota = '0'
ip_limit = '0'
expires_at = ''

# NETMEDIA: sumber data akun adalah /etc/netmedia-panel/users.db
try:
    for ln in os.popen("netmedia-db info '$username'").read().splitlines():
        k, _, v = ln.partition('=')
        if k == 'uuid':
            uuid = v
        elif k == 'password':
            password = v
        elif k == 'expires_at':
            expires_at = v
except Exception:
    pass

# NETMEDIA: kuota & limit IP per akun disimpan di /etc/netmedia-panel/limit
try:
    with open(f'/etc/netmedia-panel/limit/{service}_{username}_quota', 'r') as f:
        val = int(f.read().strip())
        quota = str(val // (1024*1024*1024)) if val > 0 else '0'
except:
    quota = '0'

for p in (f'/etc/netmedia-panel/limit/{service}_{username}_ip', f'/etc/kyt/limit/{service}/ip/{username}'):
    try:
        with open(p, 'r') as f:
            ip_limit = f.read().strip()
        break
    except:
        continue

# NETMEDIA: SNI tersimpan per akun (nama bug dari bugs.db)
try:
    with open('/etc/netmedia-panel/sni/$username', 'r') as f:
        sni = f.read().strip()
except:
    sni = ''

# NETMEDIA: info SlowDNS (NS dnstt / NS HC, public key, port) untuk detail akun SSH
slowdns = {}
try:
    sd_domain = domain
    sd_ns  = 'ns.' + sd_domain if sd_domain else ''
    sd_ns2 = 'ns-hc.' + sd_domain if sd_domain else ''
    sd_pub = ''
    for p in ('/etc/slowdns/slowdns-server.pub', '/etc/slowdns/server.pub'):
        try:
            with open(p) as f:
                sd_pub = f.read().strip()
            break
        except Exception:
            continue
    sd_ports = os.popen("ss -ulnp 2>/dev/null | grep -oE '127.0.0.1:(5300|5301)' | cut -d: -f2 | sort -u | paste -sd, -").read().strip() or '5300,5301'
    # Add port labels for display
    sd_ports = sd_ports.replace('5300', '5300 (NS)').replace('5301', '5301 (NS HC)').replace(', ', ', ')
    sd_active = os.popen("systemctl is-active netmedia-dnstt 2>/dev/null").read().strip() == 'active' \
             or os.popen("systemctl is-active netmedia-dnstt-hc 2>/dev/null").read().strip() == 'active'
    if sd_pub:
        slowdns = {
            'active': bool(sd_active),
            'ns_domain': sd_ns,
            'ns_hc_domain': sd_ns2,
            'public_key': sd_pub,
            'ports': sd_ports,
            'upstream': '127.0.0.1:22',
        }
except Exception:
    slowdns = {}

# NETMEDIA: URL bantu (subscription, status, ovpn)
sub_host = ''
subpage = ''
try:
    with open('/etc/netmedia-panel/env', 'r', encoding='utf-8', errors='ignore') as f:
        for ln in f:
            if ln.startswith('SUB_HOST='):
                sub_host = ln.split('=', 1)[1].strip()
            elif ln.startswith('SUBPAGE='):
                subpage = ln.split('=', 1)[1].strip()
except Exception:
    pass
sub_url = f'https://{sub_host}/sub?id={username}' if (sub_host and subpage == 'y') else ''
status_url = f'https://{domain}/status' if domain else ''

print(json.dumps({
    'success': True,
    'domain': domain,
    'uuid': uuid,
    'password': password,
    'quota': quota,
    'ip_limit': ip_limit,
    'expires_at': expires_at,
    'sni': sni,
    'slowdns': slowdns,
    'sub_url': sub_url,
    'status_url': status_url,
    'username': '$username',
    'service': '$service'
}))
PYTHON;
        $res = $this->runPython($script);
        if ($res['success']) {
            return json_decode($res['output'], true);
        }
        return ['success' => false];
    }

    public function registerAccountToDb($tg_id, $service, $username, $expiredDays, $isTrial = false)
    {
        // NETMEDIA: registrasi sekarang lewat bridge netmedia-db registry (users.db).
        // Fungsi ini dipertahankan sebagai wrapper untuk backward compatibility.
        $later = date('Y-m-d', strtotime("+$expiredDays days"));
        $script = <<<PYTHON
import csv, json, os, time
path = os.environ.get('PANEL_DIR', '/opt/netmedia-panel') + '/users.db'
rows, seen = [], set()
if os.path.exists(path):
    with open(path, newline="") as fh:
        for r in csv.reader(fh, delimiter="|"):
            if len(r) < 5:
                continue
            name, exp, protos = r[0], r[1], r[4]
            for proto in [p.strip() for p in protos.split(",") if p.strip()]:
                if proto != "$service":
                    continue
                if (proto, name) in seen:
                    continue
                seen.add((proto, name))
                rows.append(name)
                break
print("EXISTS" if "$username" in rows else "NEW")
PYTHON;
        $res = $this->runPython($script);
        if (!str_contains($res['output'] ?? '', 'EXISTS')) {
            // Akun belum ada di users.db, daftarkan via bridge
            $this->executeBash('netmedia-db register ' . escapeshellarg($username) . ' ' . (int) $expiredDays . ' ' . escapeshellarg($service) . ' ""');
        }
        return $res;
    }
    public function updateAccountExpiry($service, $username, $expiresAt)
    {
        $serviceJson = json_encode($service, JSON_UNESCAPED_SLASHES);
        $userJson = json_encode($username, JSON_UNESCAPED_SLASHES);
        $expJson = json_encode($expiresAt, JSON_UNESCAPED_SLASHES);

        $script = <<<PYTHON
import sqlite3, json
service = json.loads('{$serviceJson}')
username = json.loads('{$userJson}')
expires_at = json.loads('{$expJson}')
try:
    c = sqlite3.connect('/usr/bin/kyt/database.db')
    c.execute(
        "UPDATE account_registry SET expires_at = ?, updated_at = datetime('now','localtime') WHERE service = ? AND username = ? AND active = 1",
        (str(expires_at).strip(), str(service).strip(), str(username).strip())
    )
    c.commit()
    print('OK')
except Exception as e:
    print(f'ERROR: {e}')
PYTHON;
        $res = $this->runPython($script);
        if (strpos($res['output'], 'ERROR:') !== false) {
            \Illuminate\Support\Facades\Log::error("Failed to update account expiry: " . $res['output']);
        }
        return $res;
    }

    public function renewSshAccount($username, $days, $limitIp)
    {
        $safeUser = escapeshellarg($username);
        $days = (int) $days;
        $limitIp = (int) $limitIp;

        $script = <<<BASH
exp_raw=\$(chage -l {$safeUser} | awk -F": " '/Account expires/ {print \$2}')
if [ -z "\$exp_raw" ] || [ "\$exp_raw" = "never" ] || [ "\$exp_raw" = "Never" ]; then
    base_ts=\$(date +%s)
else
    base_ts=\$(date -d "\$exp_raw" +%s 2>/dev/null || date +%s)
fi
now_ts=\$(date +%s)
if [ "\$base_ts" -lt "\$now_ts" ]; then
    base_ts=\$now_ts
fi
target_ts=\$((base_ts + {$days}*86400))
new_exp=\$(date -u -d "@\${target_ts}" +%Y-%m-%d)
passwd -u {$safeUser} >/dev/null 2>&1 || usermod -U {$safeUser} >/dev/null 2>&1 || true
rm -f /etc/netmedia-panel/limit/ssh_{$username}_susp /etc/netmedia-panel/limit/ssh_{$username}.state
usermod -e "\$new_exp" {$safeUser}
if [ {$limitIp} -gt 0 ]; then
  mkdir -p /etc/netmedia-panel/limit
  echo "{$limitIp}" > /etc/netmedia-panel/limit/ssh_{$username}_ip
else
  rm -f /etc/netmedia-panel/limit/ssh_{$username}_ip
fi
echo "\$new_exp"
BASH;

        $res = $this->executeBash($script);
        $newExp = trim($res['output'] ?? '');
        if (!$res['success'] || $newExp === '') {
            return ['success' => false, 'error' => $res['error'] ?? 'Renew SSH failed'];
        }

        return ['success' => true, 'expires_at' => $newExp];
    }

    public function reduceSshAccount($username, $days, $limitIp)
    {
        $safeUser = escapeshellarg($username);
        $days = (int) $days;
        $limitIp = (int) $limitIp;

        $script = <<<BASH
exp_raw=\$(chage -l {$safeUser} | awk -F": " '/Account expires/ {print \$2}')
if [ -z "\$exp_raw" ] || [ "\$exp_raw" = "never" ] || [ "\$exp_raw" = "Never" ]; then
    base_ts=\$(date +%s)
else
    base_ts=\$(date -d "\$exp_raw" +%s 2>/dev/null || date +%s)
fi
now_ts=\$(date +%s)
target_ts=\$((base_ts - {$days}*86400))
if [ "\$target_ts" -lt "\$now_ts" ]; then
    target_ts=\$now_ts
fi
new_exp=\$(date -u -d "@\${target_ts}" +%Y-%m-%d)
usermod -e "\$new_exp" {$safeUser}
if [ {$limitIp} -gt 0 ]; then
  mkdir -p /etc/netmedia-panel/limit
  echo "{$limitIp}" > /etc/netmedia-panel/limit/ssh_{$username}_ip
fi
echo "\$new_exp"
BASH;

        $res = $this->executeBash($script);
        $newExp = trim($res['output'] ?? '');
        if (!$res['success'] || $newExp === '') {
            return ['success' => false, 'error' => $res['error'] ?? 'Reduce SSH duration failed'];
        }

        return ['success' => true, 'expires_at' => $newExp];
    }

    public function reduceXrayAccount($service, $username, $days, $quota, $limitIp)
    {
        // NETMEDIA: sumber kebenaran = /etc/netmedia-panel/users.db (lewat bridge),
        // bukan /etc/xray/config.json yang hanya hasil generate.
        $safeUser = escapeshellarg($username);
        $days = max(1, (int) $days);
        $quota = (int) $quota;
        $limitIp = (int) $limitIp;

        $this->executeBash("netmedia-db reduce {$safeUser} {$days}");
        $this->writeAccountLimits($service, $username, $quota, $limitIp, false);
        $this->executeBash('systemctl restart netmedia-xray >/dev/null 2>&1 || true');

        $exp = $this->readExpiryFromBridge($username);
        if ($exp === '') {
            return ['success' => false, 'error' => 'Reduce Xray failed: akun tidak ditemukan di users.db'];
        }

        return ['success' => true, 'expires_at' => $exp];
    }

    public function renewXrayAccount($service, $username, $days, $quota, $limitIp)
    {
        // NETMEDIA: renew lewat bridge (users.db), lalu regenerate config Xray.
        $safeUser = escapeshellarg($username);
        $days = max(1, (int) $days);
        $quota = (int) $quota;
        $limitIp = (int) $limitIp;

        $this->executeBash("rm -f " . escapeshellarg("/etc/netmedia-panel/suspended/{$username}"));
        $this->executeBash("netmedia-db renew {$safeUser} {$days}");
        $this->writeAccountLimits($service, $username, $quota, $limitIp, true);
        $this->executeBash('systemctl restart netmedia-xray >/dev/null 2>&1 || true');

        $exp = $this->readExpiryFromBridge($username);
        if ($exp === '') {
            return ['success' => false, 'error' => 'Renew Xray failed: akun tidak ditemukan di users.db'];
        }

        return ['success' => true, 'expires_at' => $exp];
    }

    private function readExpiryFromBridge(string $username): string
    {
        $info = (string) ($this->executeBash('netmedia-db info ' . escapeshellarg($username))['output'] ?? '');
        foreach (explode("\n", $info) as $ln) {
            if (str_starts_with(trim($ln), 'expires_at=')) {
                return trim(substr(trim($ln), 11));
            }
        }
        return '';
    }

    /**
     * Tulis kuota & limit IP ke lokasi NETMEDIA (/etc/netmedia-panel/limit).
     * $quotaGb dalam GB, 0 = unlimited (file dihapus).
     */
    private function writeAccountLimits(string $service, string $username, int $quotaGb, int $limitIp, bool $replaceQuota): void
    {
        $dir = '/etc/netmedia-panel/limit';
        $quotaFile = escapeshellarg("{$dir}/{$service}_{$username}_quota");
        $ipFile = escapeshellarg("{$dir}/{$service}_{$username}_ip");

        if ($limitIp > 0) {
            $this->executeBash("mkdir -p {$dir} && printf '%s\\n' " . escapeshellarg((string) $limitIp) . " > {$ipFile}");
        }

        if ($replaceQuota || $quotaGb > 0) {
            if ($quotaGb > 0) {
                $bytes = $quotaGb * 1024 * 1024 * 1024;
                $this->executeBash("mkdir -p {$dir} && printf '%s\\n' " . escapeshellarg((string) $bytes) . " > {$quotaFile}");
            } else {
                $this->executeBash("rm -f {$quotaFile}");
            }
        }
    }

    public function updateSshAccount(
        string $username,
        string $expiryMode = 'keep',
        int $days = 0,
        ?string $targetDate = null,
        ?int $limitIp = null,
        ?string $password = null,
        bool $reactivate = false
    ): array {
        $payloadB64 = base64_encode(json_encode([
            'username' => $username,
            'expiry_mode' => $expiryMode,
            'days' => max(0, min(365, $days)),
            'target_date' => $targetDate,
            'limit_ip' => $limitIp,
            'password' => $password,
            'reactivate' => $reactivate,
        ]));

        $script = <<<PYTHON
import base64, datetime as DT, json, os, subprocess

cfg = json.loads(base64.b64decode("{$payloadB64}").decode("utf-8"))
username = cfg["username"]
mode = cfg["expiry_mode"]
days = int(cfg["days"] or 0)
target_date = cfg["target_date"]
limit_ip = cfg["limit_ip"]
password = cfg["password"]
reactivate = bool(cfg["reactivate"])

if subprocess.run(["id", "-u", username], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode != 0:
    print("ERROR: user not found")
    raise SystemExit(1)

current_exp = None
try:
    out = subprocess.check_output(["chage", "-l", username], text=True, stderr=subprocess.DEVNULL)
    for line in out.splitlines():
        if "Account expires" in line:
            raw = line.split(":", 1)[1].strip()
            if raw and raw.lower() != "never":
                dt_str = subprocess.check_output(["date", "-d", raw, "+%Y-%m-%d"], text=True, stderr=subprocess.DEVNULL).strip()
                current_exp = DT.date.fromisoformat(dt_str)
            break
except Exception:
    pass

today = DT.date.today()
base_exp = current_exp if current_exp is not None else today
new_exp = base_exp

if mode == "add" and days > 0:
    anchor = base_exp if base_exp >= today else today
    new_exp = anchor + DT.timedelta(days=days)
elif mode == "reduce" and days > 0:
    new_exp = base_exp - DT.timedelta(days=days)
    if new_exp < today:
        new_exp = today
elif mode == "set_date" and target_date:
    try:
        new_exp = DT.date.fromisoformat(str(target_date).strip())
    except Exception:
        print("ERROR: invalid target_date")
        raise SystemExit(1)

if mode != "keep":
    subprocess.run(["usermod", "-e", new_exp.isoformat(), username], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)

if password is not None and str(password) != "":
    p = subprocess.run(["chpasswd"], input=f"{username}:{password}\\n", text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    if p.returncode != 0:
        print("ERROR: failed to change ssh password")
        raise SystemExit(1)

if limit_ip is not None and int(limit_ip) > 0:
    os.makedirs("/etc/netmedia-panel/limit", exist_ok=True)
    with open(f"/etc/netmedia-panel/limit/ssh_{username}_ip", "w", encoding="utf-8") as fh:
        fh.write(str(int(limit_ip)))
    try:
        os.remove(f"/etc/netmedia-panel/limit/.state/ssh/{username}.state")
    except Exception:
        pass

susp_file = f"/etc/netmedia-panel/suspended/ssh/{username}"
if reactivate:
    subprocess.run(["passwd", "-u", username], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)
    subprocess.run(["usermod", "-U", username], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)
    try:
        os.remove(susp_file)
    except Exception:
        pass
    try:
        os.remove(f"/etc/netmedia-panel/limit/.state/ssh/{username}.state")
    except Exception:
        pass
elif os.path.isfile(susp_file) and mode != "keep":
    try:
        parts = open(susp_file, "r", encoding="utf-8", errors="ignore").read().strip().split(None, 2)
        lock_tok = parts[1] if len(parts) >= 2 else "locked"
        reason_tok = parts[2] if len(parts) >= 3 else "manual"
        with open(susp_file, "w", encoding="utf-8") as sf:
            sf.write(f"{new_exp.isoformat()} {lock_tok} {reason_tok}\\n")
    except Exception:
        pass

is_still_suspended = os.path.isfile(susp_file)
print(json.dumps({
    "expires_at": new_exp.isoformat(),
    "status": "suspended" if is_still_suspended else "active",
}))
PYTHON;

        $res = $this->runPython($script);
        $rawOut = trim((string) ($res['output'] ?? ''));
        if (!$res['success'] || $rawOut === '' || str_starts_with($rawOut, 'ERROR:')) {
            return ['success' => false, 'error' => $res['error'] ?? $rawOut ?: 'Update SSH failed'];
        }
        $decoded = json_decode($rawOut, true);
        if (!is_array($decoded) || empty($decoded['expires_at'])) {
            return ['success' => false, 'error' => 'Invalid SSH update response: ' . $rawOut];
        }

        return [
            'success' => true,
            'expires_at' => (string) $decoded['expires_at'],
            'status' => (string) ($decoded['status'] ?? 'active'),
        ];
    }

    public function updateXrayAccount(
        string $service,
        string $username,
        string $expiryMode = 'keep',
        int $days = 0,
        ?string $targetDate = null,
        ?int $quota = null,
        ?int $limitIp = null,
        bool $reactivate = false
    ): array {
        // NETMEDIA: semua perubahan akun lewat users.db (bridge), bukan config.json.
        $safeUser = escapeshellarg($username);
        $days = max(0, min(365, $days));

        if ($reactivate) {
            $this->executeBash("rm -f " . escapeshellarg("/etc/netmedia-panel/suspended/{$username}"));
        }

        if ($expiryMode === 'add' && $days > 0) {
            $this->executeBash("netmedia-db renew {$safeUser} {$days}");
        } elseif ($expiryMode === 'reduce' && $days > 0) {
            $this->executeBash("netmedia-db reduce {$safeUser} {$days}");
        } elseif ($expiryMode === 'set_date' && $targetDate) {
            $ts = strtotime($targetDate);
            if ($ts !== false) {
                $this->executeBash('netmedia-db setexpiry ' . $safeUser . ' ' . (int) $ts);
            }
        }

        if ($quota !== null || $limitIp !== null) {
            $this->writeAccountLimits($service, $username, (int) ($quota ?? 0), (int) ($limitIp ?? 0), $quota !== null);
        }

        $this->executeBash("rm -f " . escapeshellarg("/etc/netmedia-panel/limit/.state/{$service}/{$username}.state"));
        $this->executeBash('systemctl restart netmedia-xray >/dev/null 2>&1 || true');

        $exp = $this->readExpiryFromBridge($username);
        $suspended = trim((string) ($this->executeBash(
            'test -f ' . escapeshellarg("/etc/netmedia-panel/suspended/{$username}") . ' && echo 1 || echo 0'
        )['output'] ?? '0')) === '1';

        return [
            'success' => true,
            'expires_at' => $exp !== '' ? $exp : ($targetDate ?? ''),
            'status' => $suspended ? 'suspended' : 'active',
        ];
    }

    /**
     * Helper to run awk or grep commands for counting
     */
    public function count($command, $divisor = 1)
    {
        $res = $this->executeBash($command);
        
        if ($res['success']) {
            $val = intval(trim($res['output']));
            if ($divisor > 1) {
                $val = floor($val / $divisor);
            }
            return max(0, $val);
        }
        
        return 0;
    }
}
