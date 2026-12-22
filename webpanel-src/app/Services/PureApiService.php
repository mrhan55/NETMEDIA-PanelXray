<?php

namespace App\Services;

use App\Models\Setting;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\Schema;

class PureApiService
{
    public const DEFAULT_REDIRECT_URL = 'https://belajaridn.id';
    public const RECOVERY_TOKEN_CACHE_PREFIX = 'pure_api_recovery_token:';

    public function getConfig(): array
    {
        $envEnabled = filter_var(env('PURE_API_MODE', false), FILTER_VALIDATE_BOOLEAN);
        $envRedirect = trim((string) env('PURE_API_REDIRECT_URL', self::DEFAULT_REDIRECT_URL));
        $envAdminKey = trim((string) env('PURE_API_ADMIN_KEY', ''));
        $blockAllWeb = filter_var(env('PURE_API_BLOCK_ALL_WEB', false), FILTER_VALIDATE_BOOLEAN);

        $dbEnabled = null;
        $dbRedirect = null;
        $dbAdminKey = null;

        try {
            if (Schema::hasTable('settings')) {
                $rows = Setting::whereIn('key', [
                    'pure_api_mode',
                    'pure_api_redirect_url',
                    'pure_api_admin_key',
                ])->pluck('value', 'key');

                if ($rows->has('pure_api_mode')) {
                    $dbEnabled = filter_var($rows->get('pure_api_mode'), FILTER_VALIDATE_BOOLEAN);
                }
                if ($rows->has('pure_api_redirect_url')) {
                    $dbRedirect = trim((string) $rows->get('pure_api_redirect_url'));
                }
                if ($rows->has('pure_api_admin_key')) {
                    $dbAdminKey = trim((string) $rows->get('pure_api_admin_key'));
                }
            }
        } catch (\Throwable $e) {
            // Fall back safely to .env values if DB is unavailable
        }

        $enabled = $dbEnabled !== null ? $dbEnabled : $envEnabled;
        $rawRedirect = ($dbRedirect !== null && $dbRedirect !== '') ? $dbRedirect : $envRedirect;
        $redirectUrl = $this->sanitizeRedirectUrl($rawRedirect);
        $adminKey = ($dbAdminKey !== null && $dbAdminKey !== '') ? $dbAdminKey : $envAdminKey;

        return [
            'enabled' => $enabled,
            'redirect_url' => $redirectUrl,
            'admin_key' => $adminKey,
            'block_all_web' => $blockAllWeb,
        ];
    }

    public function getStatus(): array
    {
        $config = $this->getConfig();
        $adminKey = $config['admin_key'];

        return [
            'enabled' => $config['enabled'],
            'redirect_url' => $config['redirect_url'],
            'has_admin_key' => $adminKey !== '',
            'admin_key_preview' => $adminKey !== ''
                ? substr($adminKey, 0, min(8, strlen($adminKey))) . '...'
                : '',
            'block_all_web' => $config['block_all_web'],
        ];
    }

    public function update(bool $enabled, ?string $redirectUrl = null, ?string $adminKey = null): array
    {
        $current = $this->getConfig();

        $resolvedRedirect = ($redirectUrl !== null && trim($redirectUrl) !== '')
            ? $this->sanitizeRedirectUrl($redirectUrl)
            : $current['redirect_url'];

        $resolvedAdminKey = $adminKey !== null ? trim($adminKey) : $current['admin_key'];
        if ($enabled && $resolvedAdminKey === '') {
            $resolvedAdminKey = 'adm_' . bin2hex(random_bytes(12));
        }

        $enabledStr = $enabled ? 'true' : 'false';

        Setting::updateOrCreate(['key' => 'pure_api_mode'], ['value' => $enabledStr]);
        Setting::updateOrCreate(['key' => 'pure_api_redirect_url'], ['value' => $resolvedRedirect]);
        if ($adminKey !== null || $resolvedAdminKey !== '') {
            Setting::updateOrCreate(['key' => 'pure_api_admin_key'], ['value' => $resolvedAdminKey]);
        }

        $this->syncEnvValue('PURE_API_MODE', $enabledStr);
        $this->syncEnvValue('PURE_API_REDIRECT_URL', $resolvedRedirect);

        return $this->getStatus();
    }

    public function rotateAdminKey(): string
    {
        $newKey = 'adm_' . bin2hex(random_bytes(12));
        Setting::updateOrCreate(['key' => 'pure_api_admin_key'], ['value' => $newKey]);

        return $newKey;
    }

    public function issueRecoveryLink(int $ttlMinutes = 15, ?string $baseUrl = null): array
    {
        $ttl = max(1, min(60, $ttlMinutes));
        $token = bin2hex(random_bytes(32));
        $expiresAt = now()->addMinutes($ttl);

        Cache::put(
            self::RECOVERY_TOKEN_CACHE_PREFIX . hash('sha256', $token),
            [
                'issued_at' => now()->toIso8601String(),
                'expires_at' => $expiresAt->toIso8601String(),
            ],
            $expiresAt
        );

        $resolvedBase = $this->resolvePanelBaseUrl($baseUrl);
        $loginUrl = $resolvedBase . '/login?recovery_token=' . $token;

        return [
            'login_url' => $loginUrl,
            'expires_in_seconds' => $ttl * 60,
            'expires_at' => $expiresAt->toIso8601String(),
            'one_time' => true,
            'pure_api_enabled' => $this->getConfig()['enabled'],
        ];
    }

    public function consumeRecoveryToken(string $token): bool
    {
        $trimmed = trim($token);
        if ($trimmed === '' || strlen($trimmed) > 128) {
            return false;
        }

        $cacheKey = self::RECOVERY_TOKEN_CACHE_PREFIX . hash('sha256', $trimmed);
        $payload = Cache::pull($cacheKey);

        return $payload !== null;
    }

    public function sanitizeRedirectUrl(string $url): string
    {
        $trimmed = trim($url);
        if ($trimmed !== '' && preg_match('#^https?://#i', $trimmed) && filter_var($trimmed, FILTER_VALIDATE_URL)) {
            return $trimmed;
        }

        return self::DEFAULT_REDIRECT_URL;
    }

    public function resolvePanelBaseUrl(?string $preferredBaseUrl = null): string
    {
        $candidate = trim((string) ($preferredBaseUrl ?? ''));
        if ($candidate !== '' && preg_match('#^https?://#i', $candidate)) {
            return rtrim($candidate, '/');
        }

        $appUrl = trim((string) config('app.url', ''));
        if ($appUrl !== '' && preg_match('#^https?://#i', $appUrl) && !str_contains(strtolower($appUrl), 'localhost')) {
            return rtrim($appUrl, '/');
        }

        // NETMEDIA: domain utama ada di /etc/netmedia-panel/env (DOMAIN=...), fallback lama /etc/xray/domain.
        $domain = '';
        $envRaw = @file_get_contents('/etc/netmedia-panel/env');
        if ($envRaw !== false && preg_match('/^DOMAIN=(.*)$/m', $envRaw, $m)) {
            $domain = trim($m[1]);
        }
        if ($domain === '' && is_readable('/etc/xray/domain')) {
            $domain = trim((string) @file_get_contents('/etc/xray/domain'));
        }
        if ($domain !== '' && preg_match('/^[a-zA-Z0-9.-]+$/', $domain)) {
            return 'https://' . $domain;
        }

        return rtrim($appUrl !== '' ? $appUrl : 'http://localhost', '/');
    }

    private function syncEnvValue(string $key, string $value): void
    {
        if (app()->environment('testing')) {
            return;
        }

        $path = base_path('.env');
        if (!file_exists($path) || !is_writable($path)) {
            return;
        }

        try {
            $content = (string) file_get_contents($path);
            $escaped = str_replace('"', '\\"', $value);

            if (preg_match("/^{$key}=/m", $content)) {
                $content = (string) preg_replace("/^{$key}=.*/m", "{$key}=\"{$escaped}\"", $content);
            } else {
                $content .= "\n{$key}=\"{$escaped}\"\n";
            }

            file_put_contents($path, $content);
        } catch (\Throwable $e) {
            // Non-fatal: DB settings remain the source of truth
        }
    }
}
