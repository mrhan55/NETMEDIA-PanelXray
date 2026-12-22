<?php

namespace App\Services;

use Illuminate\Support\Facades\Cache;

class PanelLicenseGuardService
{
    public const CACHE_KEY_DMI_UUID = 'panel_license:dmi_uuid';

    public function shouldEnforce(): bool
    {
        $mode = config('panel_license.enforce', 'auto');
        if ($mode === true || $mode === 'true' || $mode === '1' || $mode === 1) {
            return true;
        }
        if ($mode === false || $mode === 'false' || $mode === '0' || $mode === 0) {
            return false;
        }

        // 'auto' mode: enforce whenever the VPS was provisioned with an ECDSA public key
        $dir = rtrim((string) config('panel_license.license_dir', '/etc/panelxray'), '/\\');
        return is_readable($dir . DIRECTORY_SEPARATOR . 'license_pub.pem');
    }

    /**
     * Verify local ECDSA P-256 signed license lease offline (zero network latency).
     *
     * @return array{valid: bool, status: string, message: string, payload: array|null}
     */
    public function verify(?int $nowTs = null): array
    {
        $now = $nowTs ?? time();
        $dir = rtrim((string) config('panel_license.license_dir', '/etc/panelxray'), '/\\');
        $pubPath = $dir . DIRECTORY_SEPARATOR . 'license_pub.pem';
        $b64Path = $dir . DIRECTORY_SEPARATOR . 'lease.b64';
        $sigPath = $dir . DIRECTORY_SEPARATOR . 'lease.sig';
        $revokedPath = $dir . DIRECTORY_SEPARATOR . 'lease.revoked';

        if (is_file($revokedPath)) {
            $reason = trim((string) @file_get_contents($revokedPath));
            return [
                'valid' => false,
                'status' => 'REVOKED',
                'message' => $reason !== '' ? $reason : 'Lisensi PanelXray telah dicabut atau ditangguhkan.',
                'payload' => null,
            ];
        }

        if (!is_readable($pubPath) || !is_readable($b64Path) || !is_readable($sigPath)) {
            return [
                'valid' => false,
                'status' => 'MISSING',
                'message' => 'File lisensi ECDSA tidak ditemukan. Jalankan: panelxray-license-sync activate',
                'payload' => null,
            ];
        }

        $pubPem = trim((string) @file_get_contents($pubPath));
        $payloadB64 = trim((string) @file_get_contents($b64Path));
        $sigB64 = trim((string) @file_get_contents($sigPath));

        $rawPayload = base64_decode($payloadB64, true);
        $rawSig = base64_decode($sigB64, true);
        if ($pubPem === '' || $rawPayload === false || $rawSig === false || $rawPayload === '' || $rawSig === '') {
            return [
                'valid' => false,
                'status' => 'INVALID',
                'message' => 'Format file lisensi rusak atau tidak lengkap.',
                'payload' => null,
            ];
        }

        $pubKey = @openssl_pkey_get_public($pubPem);
        if ($pubKey === false || openssl_verify($rawPayload, $rawSig, $pubKey, OPENSSL_ALGO_SHA256) !== 1) {
            return [
                'valid' => false,
                'status' => 'TAMPERED',
                'message' => 'Tanda tangan kriptografi ECDSA P-256 lisensi tidak valid.',
                'payload' => null,
            ];
        }

        $payload = json_decode($rawPayload, true);
        if (!is_array($payload)) {
            return [
                'valid' => false,
                'status' => 'INVALID',
                'message' => 'Payload JSON lisensi tidak valid.',
                'payload' => null,
            ];
        }

        if (($payload['status'] ?? '') !== 'active') {
            return [
                'valid' => false,
                'status' => 'REVOKED',
                'message' => 'Status lisensi tidak aktif: ' . (string) ($payload['status'] ?? 'unknown'),
                'payload' => $payload,
            ];
        }

        $leaseMachine = strtolower(trim((string) ($payload['machine_id_hash'] ?? '')));
        $localMachine = $this->resolveLocalMachineIdHash();
        if ($leaseMachine !== '' && $localMachine !== '' && !hash_equals($leaseMachine, $localMachine)) {
            return [
                'valid' => false,
                'status' => 'MACHINE_MISMATCH',
                'message' => 'Identitas mesin VPS tidak cocok dengan lisensi.',
                'payload' => $payload,
            ];
        }

        $expiresTs = (int) ($payload['expires_ts'] ?? 0);
        if ($expiresTs > 0 && $now > $expiresTs) {
            return [
                'valid' => false,
                'status' => 'EXPIRED',
                'message' => 'Masa aktif lisensi PanelXray telah berakhir.',
                'payload' => $payload,
            ];
        }

        $leaseUntilTs = (int) ($payload['lease_until_ts'] ?? 0);
        if ($leaseUntilTs <= 0 || $now > $leaseUntilTs) {
            return [
                'valid' => false,
                'status' => 'LEASE_EXPIRED',
                'message' => 'Grace period offline 72 jam habis. Jalankan: panelxray-license-sync refresh',
                'payload' => $payload,
            ];
        }

        $manifestErr = $this->verifyManifestIntegrity($dir, $pubKey);
        if ($manifestErr !== null) {
            return $manifestErr;
        }

        return [
            'valid' => true,
            'status' => 'ACTIVE',
            'message' => 'Lisensi PanelXray aktif dan terverifikasi ECDSA P-256.',
            'payload' => $payload,
        ];
    }

    /**
     * Verify ECDSA-signed integrity manifest and critical WebPanel PHP guard files (<0.5ms).
     *
     * @param mixed $pubKey
     * @return array{valid: bool, status: string, message: string, payload: null}|null
     */
    private function verifyManifestIntegrity(string $dir, $pubKey): ?array
    {
        $manifestB64Path = $dir . DIRECTORY_SEPARATOR . 'manifest.b64';
        $manifestSigPath = $dir . DIRECTORY_SEPARATOR . 'manifest.sig';

        if (!is_file($manifestB64Path) && !is_file($manifestSigPath)) {
            return null;
        }

        if (!is_readable($manifestB64Path) || !is_readable($manifestSigPath)) {
            return [
                'valid' => false,
                'status' => 'TAMPERED',
                'message' => 'File integrity manifest tidak lengkap atau tidak dapat dibaca.',
                'payload' => null,
            ];
        }

        $rawManifest = base64_decode(trim((string) @file_get_contents($manifestB64Path)), true);
        $rawSig = base64_decode(trim((string) @file_get_contents($manifestSigPath)), true);
        if ($rawManifest === false || $rawSig === false || $rawManifest === '' || $rawSig === '') {
            return [
                'valid' => false,
                'status' => 'TAMPERED',
                'message' => 'Format integrity manifest rusak.',
                'payload' => null,
            ];
        }

        if (openssl_verify($rawManifest, $rawSig, $pubKey, OPENSSL_ALGO_SHA256) !== 1) {
            return [
                'valid' => false,
                'status' => 'TAMPERED',
                'message' => 'Tanda tangan ECDSA P-256 pada integrity manifest tidak valid.',
                'payload' => null,
            ];
        }

        $decoded = json_decode($rawManifest, true);
        $files = is_array($decoded) ? ($decoded['files'] ?? null) : null;
        if (!is_array($files) || empty($files)) {
            return [
                'valid' => false,
                'status' => 'TAMPERED',
                'message' => 'Payload integrity manifest tidak valid.',
                'payload' => null,
            ];
        }

        $webPrefix = '/var/www/webpanel-mvc/';
        $guardRels = [
            'app/Http/Middleware/VerifyPanelLicense.php',
            'app/Services/PanelLicenseGuardService.php',
            'routes/api.php',
            'config/panel_license.php',
        ];

        foreach ($files as $manifestPath => $expectedHash) {
            if (!is_string($manifestPath) || !is_string($expectedHash)) {
                continue;
            }
            $expected = strtolower(trim($expectedHash));
            if (!preg_match('/^[a-f0-9]{64}$/', $expected)) {
                continue;
            }

            $localFile = null;
            if (str_starts_with($manifestPath, $webPrefix)) {
                $rel = substr($manifestPath, strlen($webPrefix));
                if (!in_array($rel, $guardRels, true)) {
                    continue;
                }
                $candidate = base_path($rel);
                $localFile = is_file($candidate) ? $candidate : $manifestPath;
            } elseif (!str_starts_with($manifestPath, '/usr/local/')) {
                // Allow verifying explicit non-/usr/local paths (e.g. test fixtures)
                $localFile = $manifestPath;
            } else {
                // /usr/local/* scripts are verified by vpn-bridge.py and cron refresh
                continue;
            }

            if (!is_file($localFile) || !is_readable($localFile)) {
                return [
                    'valid' => false,
                    'status' => 'TAMPERED',
                    'message' => "File guard WebPanel hilang atau tidak terbaca ({$manifestPath}).",
                    'payload' => null,
                ];
            }

            $actual = @hash_file('sha256', $localFile);
            if (!is_string($actual) || !hash_equals($expected, strtolower($actual))) {
                return [
                    'valid' => false,
                    'status' => 'TAMPERED',
                    'message' => "Modifikasi ilegal terdeteksi pada file inti WebPanel ({$manifestPath}).",
                    'payload' => null,
                ];
            }
        }

        return null;
    }

    /**
     * Flush cached hardware fingerprint, trigger live heartbeat refresh via root vpn-bridge,
     * and re-verify the signed ECDSA lease.
     *
     * @return array{valid: bool, status: string, message: string, payload: array|null, sync_output: string}
     */
    public function syncNow(): array
    {
        Cache::forget(self::CACHE_KEY_DMI_UUID);

        $syncOutput = '';
        try {
            $vpn = app(VpnService::class);
            $res = $vpn->executeBash('/usr/local/sbin/panelxray-license-sync refresh 2>&1 || true');
            $syncOutput = trim((string) ($res['output'] ?? $res['error'] ?? ''));
        } catch (\Throwable $e) {
            $syncOutput = 'Bridge sync skipped: ' . $e->getMessage();
        }

        $verified = $this->verify();
        $verified['sync_output'] = $syncOutput;

        return $verified;
    }

    public function resolveLocalMachineIdHash(): string
    {
        $override = config('panel_license.machine_id_override');
        if (is_string($override) && trim($override) !== '') {
            return strtolower(trim($override));
        }

        $midPath = (string) config('panel_license.machine_id_path', '/etc/machine-id');
        $dmiPath = (string) config('panel_license.dmi_uuid_path', '/sys/class/dmi/id/product_uuid');

        $mid = is_readable($midPath) ? trim((string) @file_get_contents($midPath)) : '';
        $dmi = '';

        if (is_readable($dmiPath)) {
            $dmi = trim((string) @file_get_contents($dmiPath));
        } elseif ($this->shouldReadDmiViaBridge($dmiPath)) {
            $dmi = $this->resolveDmiUuidViaBridge();
        }

        $raw = "{$mid}:{$dmi}";
        if ($raw === ':') {
            return '';
        }

        return strtolower(hash('sha256', $raw));
    }

    private function shouldReadDmiViaBridge(string $dmiPath): bool
    {
        if (config('panel_license.force_bridge_dmi_lookup', false)) {
            return true;
        }

        // On Linux, /sys/class/dmi/id/product_uuid is 0400 root:root so www-data cannot read it directly.
        return PHP_OS_FAMILY === 'Linux' && ($dmiPath === '/sys/class/dmi/id/product_uuid' || file_exists($dmiPath));
    }

    private function resolveDmiUuidViaBridge(): string
    {
        $cached = Cache::get(self::CACHE_KEY_DMI_UUID);
        if (is_string($cached) && $cached !== '') {
            return $cached;
        }

        try {
            $vpn = app(VpnService::class);
            $res = $vpn->executeBash("tr -d ' \\t\\r\\n' < /sys/class/dmi/id/product_uuid 2>/dev/null || true");
            $val = trim((string) ($res['output'] ?? ''));
            if ($val !== '' && preg_match('/^[A-Za-z0-9_-]{8,128}$/', $val)) {
                Cache::put(self::CACHE_KEY_DMI_UUID, $val, 300);
                return $val;
            }
        } catch (\Throwable) {
            // Fall through gracefully if bridge is temporarily unavailable
        }

        return '';
    }
}
